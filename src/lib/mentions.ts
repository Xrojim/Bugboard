import type { ProjectMember } from "@/lib/types";

export function memberName(member: ProjectMember) {
  return member.profile?.full_name || member.invited_email;
}

export function mentionToken(userId: string, name: string) {
  return `@[${name.replace(/[\[\]]/g, "")}](${userId})`;
}

export function mentionQuery(text: string, cursor: number) {
  const upto = text.slice(0, cursor);
  const match = upto.match(/(^|\s)@([^\n@]*)$/);
  if (!match) return null;
  const query = match[2] ?? "";
  const start = cursor - query.length - 1;
  return { query, start, end: cursor };
}

export function renderMentions(body: string) {
  return body.replace(/@\[([^\]]+)\]\(([0-9a-fA-F-]{36})\)/g, "@$1");
}
