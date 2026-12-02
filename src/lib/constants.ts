import type { BugStatus, Priority, Severity } from "@/lib/types";

export const STATUSES: { id: BugStatus; label: string }[] = [
  { id: "todo", label: "To Do" },
  { id: "in_progress", label: "In Progress" },
  { id: "in_review", label: "In Review" },
  { id: "completed", label: "Completed" },
];

export const PRIORITIES: { id: Priority; label: string }[] = [
  { id: "low", label: "Low" },
  { id: "medium", label: "Medium" },
  { id: "high", label: "High" },
  { id: "critical", label: "Critical" },
];

export const SEVERITIES: { id: Severity; label: string }[] = [
  { id: "trivial", label: "Trivial" },
  { id: "minor", label: "Minor" },
  { id: "major", label: "Major" },
  { id: "critical", label: "Critical" },
];

export const STATUS_LABEL: Record<BugStatus, string> = {
  todo: "To Do",
  in_progress: "In Progress",
  in_review: "In Review",
  completed: "Completed",
};

export const PRIORITY_LABEL: Record<Priority, string> = {
  low: "Low",
  medium: "Medium",
  high: "High",
  critical: "Critical",
};

export const SEVERITY_LABEL: Record<Severity, string> = {
  trivial: "Trivial",
  minor: "Minor",
  major: "Major",
  critical: "Critical",
};

export const ALLOWED_ATTACHMENT_TYPES = [
  "image/png",
  "image/jpeg",
  "image/gif",
  "image/webp",
  "video/mp4",
  "video/webm",
  "video/quicktime",
] as const;

export const EXTENSION_MIME: Record<string, string> = {
  png: "image/png",
  jpg: "image/jpeg",
  jpeg: "image/jpeg",
  gif: "image/gif",
  webp: "image/webp",
  mp4: "video/mp4",
  webm: "video/webm",
  mov: "video/quicktime",
};

export const PROFILE_COLUMNS = "id, email, full_name, avatar_url, role";

export const BUG_SELECT = `
  id, project_id, number, key, title, description, status, priority, severity,
  assignee_id, reporter_id, due_date, labels, steps_to_reproduce, environment,
  position, created_at, updated_at,
  assignee:profiles!bugs_assignee_id_fkey (${PROFILE_COLUMNS}),
  reporter:profiles!bugs_reporter_id_fkey (${PROFILE_COLUMNS})
`;

export const COMMENT_SELECT = `
  id, bug_id, author_id, parent_id, body, created_at, updated_at,
  author:profiles!comments_author_id_fkey (${PROFILE_COLUMNS})
`;

export const ACTIVITY_SELECT = `
  id, project_id, bug_id, actor_id, action, message, metadata, created_at,
  actor:profiles!activity_log_actor_id_fkey (${PROFILE_COLUMNS})
`;

export const MEMBER_SELECT = `
  id, project_id, user_id, invited_email, role, created_at,
  profile:profiles!project_members_user_id_fkey (${PROFILE_COLUMNS})
`;

export function isSupabaseConfigured() {
  return Boolean(
    process.env.NEXT_PUBLIC_SUPABASE_URL &&
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
  );
}

export function maxUploadBytes() {
  const mb = Number(process.env.NEXT_PUBLIC_MAX_UPLOAD_MB || 50);
  const safe = Number.isFinite(mb) && mb > 0 ? mb : 50;
  return safe * 1024 * 1024;
}

export function maxUploadMb() {
  return Math.round(maxUploadBytes() / (1024 * 1024));
}
