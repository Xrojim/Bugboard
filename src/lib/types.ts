export type Role = "admin" | "member";
export type BugStatus = "todo" | "in_progress" | "in_review" | "completed";
export type Priority = "low" | "medium" | "high" | "critical";
export type Severity = "trivial" | "minor" | "major" | "critical";

export type Profile = {
  id: string;
  email: string;
  full_name: string;
  avatar_url: string | null;
  role: Role;
  created_at: string;
  updated_at: string;
};

export type Project = {
  id: string;
  name: string;
  key: string;
  description: string;
  created_by: string;
  next_bug_number: number;
  created_at: string;
  updated_at: string;
};

export type ProjectMember = {
  id: string;
  project_id: string;
  user_id: string | null;
  invited_email: string;
  role: Role;
  created_at: string;
  profile: Pick<Profile, "id" | "email" | "full_name" | "avatar_url" | "role"> | null;
};

export type Bug = {
  id: string;
  project_id: string;
  number: number;
  key: string;
  title: string;
  description: string;
  status: BugStatus;
  priority: Priority;
  severity: Severity;
  assignee_id: string | null;
  reporter_id: string;
  due_date: string | null;
  labels: string[];
  steps_to_reproduce: string;
  environment: string;
  position: number;
  created_at: string;
  updated_at: string;
  assignee: Pick<Profile, "id" | "email" | "full_name" | "avatar_url" | "role"> | null;
  reporter: Pick<Profile, "id" | "email" | "full_name" | "avatar_url" | "role"> | null;
};

export type Comment = {
  id: string;
  bug_id: string;
  author_id: string;
  parent_id: string | null;
  body: string;
  created_at: string;
  updated_at: string;
  author: Pick<Profile, "id" | "email" | "full_name" | "avatar_url" | "role"> | null;
};

export type Attachment = {
  id: string;
  project_id: string;
  bug_id: string;
  comment_id: string | null;
  file_path: string;
  file_name: string;
  mime_type: string;
  size_bytes: number;
  uploader_id: string;
  created_at: string;
};

export type Activity = {
  id: string;
  project_id: string;
  bug_id: string | null;
  actor_id: string | null;
  action: string;
  message: string;
  metadata: Record<string, unknown>;
  created_at: string;
  actor: Pick<Profile, "id" | "email" | "full_name" | "avatar_url" | "role"> | null;
};

export type AppNotification = {
  id: string;
  user_id: string;
  project_id: string | null;
  bug_id: string | null;
  actor_id: string | null;
  type: string;
  message: string;
  read: boolean;
  created_at: string;
};

export type BugDraft = {
  title: string;
  description: string;
  status: BugStatus;
  priority: Priority;
  severity: Severity;
  assignee_id: string | null;
  due_date: string | null;
  labels: string[];
  steps_to_reproduce: string;
  environment: string;
};
