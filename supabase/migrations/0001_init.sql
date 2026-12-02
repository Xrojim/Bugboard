-- Bugboard schema
-- Run this entire file once in the Supabase SQL editor (or via the Supabase CLI).
-- It creates tables, indexes, triggers, Row Level Security, storage buckets, and Realtime.

-- ---------------------------------------------------------------------------
-- Extensions
-- ---------------------------------------------------------------------------

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------

do $$ begin
  create type public.bug_status as enum ('todo', 'in_progress', 'in_review', 'completed');
exception when duplicate_object then null;
end $$;

do $$ begin
  create type public.bug_priority as enum ('low', 'medium', 'high', 'critical');
exception when duplicate_object then null;
end $$;

do $$ begin
  create type public.bug_severity as enum ('trivial', 'minor', 'major', 'critical');
exception when duplicate_object then null;
end $$;

do $$ begin
  create type public.app_role as enum ('admin', 'member');
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null unique,
  full_name text not null default '',
  avatar_url text,
  role public.app_role not null default 'member',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.projects (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 80),
  key text not null unique check (key ~ '^[A-Z][A-Z0-9]{1,9}$'),
  description text not null default '',
  created_by uuid not null references public.profiles (id),
  next_bug_number integer not null default 1 check (next_bug_number >= 1),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.project_members (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  user_id uuid references public.profiles (id) on delete cascade,
  invited_email text not null,
  role public.app_role not null default 'member',
  created_at timestamptz not null default now(),
  unique (project_id, invited_email)
);

create unique index if not exists project_members_project_user_unique
  on public.project_members (project_id, user_id)
  where user_id is not null;

create index if not exists project_members_user_id_idx
  on public.project_members (user_id);

create index if not exists project_members_email_idx
  on public.project_members (lower(invited_email));

create table if not exists public.bugs (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  number integer not null check (number > 0),
  key text not null,
  title text not null check (char_length(trim(title)) between 1 and 200),
  description text not null default '',
  status public.bug_status not null default 'todo',
  priority public.bug_priority not null default 'medium',
  severity public.bug_severity not null default 'minor',
  assignee_id uuid references public.profiles (id) on delete set null,
  reporter_id uuid not null references public.profiles (id),
  due_date date,
  labels text[] not null default '{}',
  steps_to_reproduce text not null default '',
  environment text not null default '',
  position double precision not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (project_id, number),
  unique (project_id, key)
);

create index if not exists bugs_project_status_position_idx
  on public.bugs (project_id, status, position);

create index if not exists bugs_assignee_idx on public.bugs (assignee_id);
create index if not exists bugs_reporter_idx on public.bugs (reporter_id);
create index if not exists bugs_project_updated_idx on public.bugs (project_id, updated_at desc);
create index if not exists bugs_labels_idx on public.bugs using gin (labels);

create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  bug_id uuid not null references public.bugs (id) on delete cascade,
  author_id uuid not null references public.profiles (id),
  parent_id uuid references public.comments (id) on delete cascade,
  body text not null check (char_length(trim(body)) > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists comments_bug_created_idx
  on public.comments (bug_id, created_at);

create index if not exists comments_parent_idx on public.comments (parent_id);

create table if not exists public.attachments (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  bug_id uuid not null references public.bugs (id) on delete cascade,
  comment_id uuid references public.comments (id) on delete cascade,
  file_path text not null unique,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null check (size_bytes > 0 and size_bytes <= 52428800),
  uploader_id uuid not null references public.profiles (id),
  created_at timestamptz not null default now()
);

create index if not exists attachments_bug_idx on public.attachments (bug_id);
create index if not exists attachments_comment_idx on public.attachments (comment_id);
create index if not exists attachments_project_idx on public.attachments (project_id);

create table if not exists public.activity_log (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  bug_id uuid references public.bugs (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  action text not null,
  message text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists activity_bug_created_idx
  on public.activity_log (bug_id, created_at desc);

create index if not exists activity_project_created_idx
  on public.activity_log (project_id, created_at desc);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  project_id uuid references public.projects (id) on delete cascade,
  bug_id uuid references public.bugs (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  type text not null,
  message text not null,
  read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, read, created_at desc);

create index if not exists profiles_email_lower_idx on public.profiles (lower(email));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.status_label(s public.bug_status)
returns text
language sql
immutable
as $$
  select case s
    when 'todo' then 'To Do'
    when 'in_progress' then 'In Progress'
    when 'in_review' then 'In Review'
    when 'completed' then 'Completed'
  end;
$$;

create or replace function public.priority_label(p public.bug_priority)
returns text
language sql
immutable
as $$
  select case p
    when 'low' then 'Low'
    when 'medium' then 'Medium'
    when 'high' then 'High'
    when 'critical' then 'Critical'
  end;
$$;

create or replace function public.severity_label(s public.bug_severity)
returns text
language sql
immutable
as $$
  select case s
    when 'trivial' then 'Trivial'
    when 'minor' then 'Minor'
    when 'major' then 'Major'
    when 'critical' then 'Critical'
  end;
$$;

create or replace function public.is_project_member(p_project_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.project_members
    where project_id = p_project_id
      and user_id = auth.uid()
  );
$$;

create or replace function public.is_project_admin(p_project_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.project_members
    where project_id = p_project_id
      and user_id = auth.uid()
      and role = 'admin'
  );
$$;

create or replace function public.is_project_user(p_project_id uuid, p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.project_members
    where project_id = p_project_id
      and user_id = p_user_id
  );
$$;

create or replace function public.bug_project_id(p_bug_id uuid)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select project_id from public.bugs where id = p_bug_id;
$$;

create or replace function public.display_name(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(nullif(trim(full_name), ''), email, 'Someone')
  from public.profiles
  where id = p_user_id;
$$;

create or replace function public.notify_user(
  p_user_id uuid,
  p_project_id uuid,
  p_bug_id uuid,
  p_actor_id uuid,
  p_type text,
  p_message text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user_id is null or p_actor_id is null or p_user_id = p_actor_id then
    return;
  end if;
  if not public.is_project_user(p_project_id, p_user_id) then
    return;
  end if;
  insert into public.notifications (user_id, project_id, bug_id, actor_id, type, message)
  values (p_user_id, p_project_id, p_bug_id, p_actor_id, p_type, p_message);
end;
$$;

-- ---------------------------------------------------------------------------
-- Auth: profile + pending invites
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  existing_count integer;
  assigned_role public.app_role;
begin
  select count(*) into existing_count from public.profiles;
  assigned_role := case when existing_count = 0 then 'admin'::public.app_role else 'member'::public.app_role end;

  insert into public.profiles (id, email, full_name, avatar_url, role)
  values (
    new.id,
    lower(coalesce(new.email, '')),
    coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'), ''), split_part(coalesce(new.email, 'user'), '@', 1)),
    nullif(new.raw_user_meta_data->>'avatar_url', ''),
    assigned_role
  );

  update public.project_members
  set user_id = new.id
  where user_id is null
    and lower(invited_email) = lower(coalesce(new.email, ''));

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Projects: creator becomes admin
-- ---------------------------------------------------------------------------

create or replace function public.add_project_creator_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  creator_email text;
begin
  select email into creator_email from public.profiles where id = new.created_by;
  insert into public.project_members (project_id, user_id, invited_email, role)
  values (new.id, new.created_by, coalesce(creator_email, ''), 'admin');
  return new;
end;
$$;

drop trigger if exists projects_add_creator on public.projects;
create trigger projects_add_creator
  after insert on public.projects
  for each row execute function public.add_project_creator_membership();

create or replace function public.normalize_member_email()
returns trigger
language plpgsql
as $$
begin
  new.invited_email := lower(trim(new.invited_email));
  return new;
end;
$$;

drop trigger if exists project_members_normalize_email on public.project_members;
create trigger project_members_normalize_email
  before insert or update of invited_email on public.project_members
  for each row execute function public.normalize_member_email();

-- ---------------------------------------------------------------------------
-- Bugs: key allocation + activity + notifications
-- ---------------------------------------------------------------------------

create or replace function public.assign_bug_key()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  proj_key text;
  n integer;
  min_pos double precision;
begin
  update public.projects
  set next_bug_number = next_bug_number + 1
  where id = new.project_id
  returning key, next_bug_number - 1 into proj_key, n;

  if proj_key is null then
    raise exception 'Project not found';
  end if;

  select coalesce(min(position), 1024) - 1024
  into min_pos
  from public.bugs
  where project_id = new.project_id
    and status = new.status;

  new.number := n;
  new.key := proj_key || '-' || n::text;
  new.position := min_pos;
  new.labels := coalesce(
    (
      select array_agg(distinct trim(label))
      from unnest(coalesce(new.labels, '{}')) as label
      where trim(label) <> ''
    ),
    '{}'
  );
  return new;
end;
$$;

drop trigger if exists bugs_assign_key on public.bugs;
create trigger bugs_assign_key
  before insert on public.bugs
  for each row execute function public.assign_bug_key();

create or replace function public.protect_bug_identity()
returns trigger
language plpgsql
as $$
begin
  new.id := old.id;
  new.project_id := old.project_id;
  new.number := old.number;
  new.key := old.key;
  new.reporter_id := old.reporter_id;
  new.created_at := old.created_at;
  new.labels := coalesce(
    (
      select array_agg(distinct trim(label))
      from unnest(coalesce(new.labels, '{}')) as label
      where trim(label) <> ''
    ),
    '{}'
  );
  return new;
end;
$$;

drop trigger if exists bugs_protect_identity on public.bugs;
create trigger bugs_protect_identity
  before update on public.bugs
  for each row execute function public.protect_bug_identity();

create or replace function public.log_bug_activity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid;
  v_name text;
  v_assignee text;
begin
  v_actor := coalesce(auth.uid(), case when tg_op = 'INSERT' then new.reporter_id else null end);
  v_name := coalesce(public.display_name(v_actor), 'Someone');

  if tg_op = 'INSERT' then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'created',
      v_name || ' created ' || new.key,
      jsonb_build_object('key', new.key, 'title', new.title)
    );

    if new.assignee_id is not null then
      v_assignee := coalesce(public.display_name(new.assignee_id), 'someone');
      insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
      values (
        new.project_id,
        new.id,
        v_actor,
        'assigned',
        v_name || ' assigned ' || new.key || ' to ' || v_assignee,
        jsonb_build_object('assignee_id', new.assignee_id)
      );
      perform public.notify_user(
        new.assignee_id,
        new.project_id,
        new.id,
        v_actor,
        'assigned',
        v_name || ' assigned ' || new.key || ' to you'
      );
    end if;
    return new;
  end if;

  if old.status is distinct from new.status then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'status_changed',
      v_name || ' moved ' || new.key || ' from ' || public.status_label(old.status) || ' to ' || public.status_label(new.status),
      jsonb_build_object('from', old.status, 'to', new.status)
    );
    perform public.notify_user(
      new.assignee_id,
      new.project_id,
      new.id,
      v_actor,
      'status_changed',
      v_name || ' moved ' || new.key || ' from ' || public.status_label(old.status) || ' to ' || public.status_label(new.status)
    );
  end if;

  if old.assignee_id is distinct from new.assignee_id then
    v_assignee := case
      when new.assignee_id is null then 'Unassigned'
      else coalesce(public.display_name(new.assignee_id), 'someone')
    end;
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'assigned',
      v_name || ' assigned ' || new.key || ' to ' || v_assignee,
      jsonb_build_object('from', old.assignee_id, 'to', new.assignee_id)
    );
    perform public.notify_user(
      new.assignee_id,
      new.project_id,
      new.id,
      v_actor,
      'assigned',
      v_name || ' assigned ' || new.key || ' to you'
    );
  end if;

  if old.priority is distinct from new.priority then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'priority_changed',
      v_name || ' changed priority of ' || new.key || ' from ' || public.priority_label(old.priority) || ' to ' || public.priority_label(new.priority),
      jsonb_build_object('from', old.priority, 'to', new.priority)
    );
    perform public.notify_user(
      new.assignee_id,
      new.project_id,
      new.id,
      v_actor,
      'bug_updated',
      v_name || ' changed priority of ' || new.key || ' to ' || public.priority_label(new.priority)
    );
  end if;

  if old.severity is distinct from new.severity then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'severity_changed',
      v_name || ' changed severity of ' || new.key || ' from ' || public.severity_label(old.severity) || ' to ' || public.severity_label(new.severity),
      jsonb_build_object('from', old.severity, 'to', new.severity)
    );
  end if;

  if old.title is distinct from new.title then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'title_changed',
      v_name || ' renamed ' || new.key || ' to "' || new.title || '"',
      jsonb_build_object('from', old.title, 'to', new.title)
    );
  end if;

  if old.due_date is distinct from new.due_date then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      new.project_id,
      new.id,
      v_actor,
      'due_date_changed',
      v_name || ' updated the due date of ' || new.key,
      jsonb_build_object('from', old.due_date, 'to', new.due_date)
    );
  end if;

  return new;
end;
$$;

drop trigger if exists bugs_log_activity on public.bugs;
create trigger bugs_log_activity
  after insert or update on public.bugs
  for each row execute function public.log_bug_activity();

-- ---------------------------------------------------------------------------
-- Comments
-- ---------------------------------------------------------------------------

create or replace function public.validate_comment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.parent_id is not null then
    if not exists (
      select 1 from public.comments
      where id = new.parent_id and bug_id = new.bug_id
    ) then
      raise exception 'Reply must belong to the same bug';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists comments_validate on public.comments;
create trigger comments_validate
  before insert or update on public.comments
  for each row execute function public.validate_comment();

create or replace function public.log_comment_activity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid;
  v_name text;
  v_project uuid;
  v_key text;
  v_assignee uuid;
  v_mentioned uuid;
  v_notified uuid[] := '{}';
  v_message text;
begin
  v_actor := coalesce(auth.uid(), new.author_id);
  v_name := coalesce(public.display_name(v_actor), 'Someone');

  select b.project_id, b.key, b.assignee_id
  into v_project, v_key, v_assignee
  from public.bugs b
  where b.id = new.bug_id;

  if tg_op = 'INSERT' then
    v_message := v_name || ' commented on ' || v_key;
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (v_project, new.bug_id, v_actor, 'commented', v_message, jsonb_build_object('comment_id', new.id));

    if v_assignee is not null and not (v_assignee = any (v_notified)) then
      perform public.notify_user(v_assignee, v_project, new.bug_id, v_actor, 'comment', v_message);
      v_notified := v_notified || v_assignee;
    end if;

    for v_mentioned in
      select distinct (m[1])::uuid
      from regexp_matches(new.body, '@\[[^\]]+\]\(([0-9a-fA-F-]{36})\)', 'g') as m
    loop
      if v_mentioned is not null and not (v_mentioned = any (v_notified)) then
        perform public.notify_user(
          v_mentioned,
          v_project,
          new.bug_id,
          v_actor,
          'mention',
          v_name || ' mentioned you on ' || v_key
        );
        v_notified := v_notified || v_mentioned;
      end if;
    end loop;
  elsif tg_op = 'UPDATE' and old.body is distinct from new.body then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      v_project,
      new.bug_id,
      v_actor,
      'comment_edited',
      v_name || ' edited a comment on ' || v_key,
      jsonb_build_object('comment_id', new.id)
    );
  elsif tg_op = 'DELETE' then
    insert into public.activity_log (project_id, bug_id, actor_id, action, message, metadata)
    values (
      v_project,
      old.bug_id,
      coalesce(auth.uid(), old.author_id),
      'comment_deleted',
      coalesce(public.display_name(coalesce(auth.uid(), old.author_id)), 'Someone') || ' deleted a comment on ' || v_key,
      jsonb_build_object('comment_id', old.id)
    );
    return old;
  end if;

  return new;
end;
$$;

drop trigger if exists comments_log_activity on public.comments;
create trigger comments_log_activity
  after insert or update or delete on public.comments
  for each row execute function public.log_comment_activity();

-- ---------------------------------------------------------------------------
-- Profile role protection
-- ---------------------------------------------------------------------------

create or replace function public.protect_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  actor_is_admin boolean;
begin
  select role = 'admin' into actor_is_admin
  from public.profiles
  where id = auth.uid();

  if new.role is distinct from old.role and coalesce(actor_is_admin, false) = false then
    new.role := old.role;
  end if;

  new.id := old.id;
  new.email := old.email;
  new.created_at := old.created_at;
  return new;
end;
$$;

drop trigger if exists profiles_protect on public.profiles;
create trigger profiles_protect
  before update on public.profiles
  for each row execute function public.protect_profile();

drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch
  before update on public.profiles
  for each row execute function public.touch_updated_at();

drop trigger if exists projects_touch on public.projects;
create trigger projects_touch
  before update on public.projects
  for each row execute function public.touch_updated_at();

drop trigger if exists bugs_touch on public.bugs;
create trigger bugs_touch
  before update on public.bugs
  for each row execute function public.touch_updated_at();

drop trigger if exists comments_touch on public.comments;
create trigger comments_touch
  before update on public.comments
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.projects enable row level security;
alter table public.project_members enable row level security;
alter table public.bugs enable row level security;
alter table public.comments enable row level security;
alter table public.attachments enable row level security;
alter table public.activity_log enable row level security;
alter table public.notifications enable row level security;

drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles
  for select to authenticated
  using (true);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

drop policy if exists "projects_select" on public.projects;
create policy "projects_select" on public.projects
  for select to authenticated
  using (public.is_project_member(id));

drop policy if exists "projects_insert" on public.projects;
create policy "projects_insert" on public.projects
  for insert to authenticated
  with check (created_by = auth.uid());

drop policy if exists "projects_update" on public.projects;
create policy "projects_update" on public.projects
  for update to authenticated
  using (public.is_project_admin(id))
  with check (public.is_project_admin(id));

drop policy if exists "projects_delete" on public.projects;
create policy "projects_delete" on public.projects
  for delete to authenticated
  using (public.is_project_admin(id));

drop policy if exists "members_select" on public.project_members;
create policy "members_select" on public.project_members
  for select to authenticated
  using (public.is_project_member(project_id) or user_id = auth.uid());

drop policy if exists "members_insert" on public.project_members;
create policy "members_insert" on public.project_members
  for insert to authenticated
  with check (public.is_project_admin(project_id));

drop policy if exists "members_update" on public.project_members;
create policy "members_update" on public.project_members
  for update to authenticated
  using (public.is_project_admin(project_id))
  with check (public.is_project_admin(project_id));

drop policy if exists "members_delete" on public.project_members;
create policy "members_delete" on public.project_members
  for delete to authenticated
  using (public.is_project_admin(project_id) and user_id is distinct from auth.uid());

drop policy if exists "bugs_select" on public.bugs;
create policy "bugs_select" on public.bugs
  for select to authenticated
  using (public.is_project_member(project_id));

drop policy if exists "bugs_insert" on public.bugs;
create policy "bugs_insert" on public.bugs
  for insert to authenticated
  with check (
    public.is_project_member(project_id)
    and reporter_id = auth.uid()
    and (assignee_id is null or public.is_project_user(project_id, assignee_id))
  );

drop policy if exists "bugs_update" on public.bugs;
create policy "bugs_update" on public.bugs
  for update to authenticated
  using (public.is_project_member(project_id))
  with check (
    public.is_project_member(project_id)
    and (assignee_id is null or public.is_project_user(project_id, assignee_id))
  );

drop policy if exists "bugs_delete" on public.bugs;
create policy "bugs_delete" on public.bugs
  for delete to authenticated
  using (public.is_project_member(project_id) and (reporter_id = auth.uid() or public.is_project_admin(project_id)));

drop policy if exists "comments_select" on public.comments;
create policy "comments_select" on public.comments
  for select to authenticated
  using (public.is_project_member(public.bug_project_id(bug_id)));

drop policy if exists "comments_insert" on public.comments;
create policy "comments_insert" on public.comments
  for insert to authenticated
  with check (
    author_id = auth.uid()
    and public.is_project_member(public.bug_project_id(bug_id))
  );

drop policy if exists "comments_update" on public.comments;
create policy "comments_update" on public.comments
  for update to authenticated
  using (author_id = auth.uid())
  with check (author_id = auth.uid());

drop policy if exists "comments_delete" on public.comments;
create policy "comments_delete" on public.comments
  for delete to authenticated
  using (author_id = auth.uid() or public.is_project_admin(public.bug_project_id(bug_id)));

drop policy if exists "attachments_select" on public.attachments;
create policy "attachments_select" on public.attachments
  for select to authenticated
  using (public.is_project_member(project_id));

drop policy if exists "attachments_insert" on public.attachments;
create policy "attachments_insert" on public.attachments
  for insert to authenticated
  with check (
    uploader_id = auth.uid()
    and public.is_project_member(project_id)
    and public.bug_project_id(bug_id) = project_id
    and (
      comment_id is null
      or exists (
        select 1 from public.comments c
        where c.id = comment_id and c.bug_id = attachments.bug_id
      )
    )
    and mime_type in ('image/png', 'image/jpeg', 'image/gif', 'image/webp', 'video/mp4', 'video/webm', 'video/quicktime')
  );

drop policy if exists "attachments_delete" on public.attachments;
create policy "attachments_delete" on public.attachments
  for delete to authenticated
  using (uploader_id = auth.uid() or public.is_project_admin(project_id));

drop policy if exists "activity_select" on public.activity_log;
create policy "activity_select" on public.activity_log
  for select to authenticated
  using (public.is_project_member(project_id));

drop policy if exists "notifications_select" on public.notifications;
create policy "notifications_select" on public.notifications
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "notifications_update" on public.notifications;
create policy "notifications_update" on public.notifications
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.projects to authenticated;
grant select, insert, update, delete on public.project_members to authenticated;
grant select, insert, update, delete on public.bugs to authenticated;
grant select, insert, update, delete on public.comments to authenticated;
grant select, insert, update, delete on public.attachments to authenticated;
grant select on public.activity_log to authenticated;
grant select, update on public.notifications to authenticated;

grant execute on function public.is_project_member(uuid) to authenticated;
grant execute on function public.is_project_admin(uuid) to authenticated;
grant execute on function public.is_project_user(uuid, uuid) to authenticated;
grant execute on function public.bug_project_id(uuid) to authenticated;
grant execute on function public.status_label(public.bug_status) to authenticated;
grant execute on function public.priority_label(public.bug_priority) to authenticated;
grant execute on function public.severity_label(public.bug_severity) to authenticated;

-- ---------------------------------------------------------------------------
-- Storage
-- Default max size is 50MB. Change file_size_limit and the attachments
-- size_bytes check together if you raise NEXT_PUBLIC_MAX_UPLOAD_MB.
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'attachments',
  'attachments',
  false,
  52428800,
  array['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'video/mp4', 'video/webm', 'video/quicktime']
)
on conflict (id) do update
set
  public = false,
  file_size_limit = 52428800,
  allowed_mime_types = array['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'video/mp4', 'video/webm', 'video/quicktime'];

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  true,
  2097152,
  array['image/png', 'image/jpeg', 'image/webp', 'image/gif']
)
on conflict (id) do update
set
  public = true,
  file_size_limit = 2097152,
  allowed_mime_types = array['image/png', 'image/jpeg', 'image/webp', 'image/gif'];

drop policy if exists "attachments_storage_read" on storage.objects;
create policy "attachments_storage_read" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'attachments'
    and public.is_project_member(((storage.foldername(name))[1])::uuid)
  );

drop policy if exists "attachments_storage_insert" on storage.objects;
create policy "attachments_storage_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'attachments'
    and public.is_project_member(((storage.foldername(name))[1])::uuid)
  );

drop policy if exists "attachments_storage_delete" on storage.objects;
create policy "attachments_storage_delete" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'attachments'
    and public.is_project_member(((storage.foldername(name))[1])::uuid)
  );

drop policy if exists "avatars_public_read" on storage.objects;
create policy "avatars_public_read" on storage.objects
  for select to public
  using (bucket_id = 'avatars');

drop policy if exists "avatars_insert_own" on storage.objects;
create policy "avatars_insert_own" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "avatars_update_own" on storage.objects;
create policy "avatars_update_own" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "avatars_delete_own" on storage.objects;
create policy "avatars_delete_own" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ---------------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------------

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['bugs', 'comments', 'attachments', 'activity_log', 'notifications', 'projects', 'project_members']
  loop
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
    execute format('alter table public.%I replica identity full', t);
  end loop;
end $$;
