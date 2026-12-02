import {
  ALLOWED_ATTACHMENT_TYPES,
  EXTENSION_MIME,
  maxUploadBytes,
  maxUploadMb,
} from "@/lib/constants";

export function fileMime(file: File) {
  if (file.type && (ALLOWED_ATTACHMENT_TYPES as readonly string[]).includes(file.type)) {
    return file.type;
  }
  const ext = file.name.split(".").pop()?.toLowerCase() ?? "";
  return EXTENSION_MIME[ext] ?? file.type;
}

export function validateAttachment(file: File) {
  const mime = fileMime(file);
  if (!(ALLOWED_ATTACHMENT_TYPES as readonly string[]).includes(mime)) {
    throw new Error("Use a PNG, JPG, GIF, WebP, MP4, WebM, or MOV file.");
  }
  if (file.size <= 0) {
    throw new Error("That file is empty.");
  }
  if (file.size > maxUploadBytes()) {
    throw new Error(`Files must be ${maxUploadMb()}MB or smaller.`);
  }
  return mime;
}

export function isImageMime(mime: string) {
  return mime.startsWith("image/");
}

export function isVideoMime(mime: string) {
  return mime.startsWith("video/");
}

export function safeFileName(name: string) {
  const cleaned = name.replace(/[^a-zA-Z0-9._-]+/g, "-").replace(/-+/g, "-");
  return cleaned.slice(0, 80) || "file";
}

export function formatBytes(bytes: number) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}
