export const MAX_BYTES = 50 * 1024 * 1024;
export const ALLOWED = new Set([
  "application/pdf", "image/jpeg", "image/png", "image/webp",
  "audio/mpeg", "audio/mp4", "video/mp4", "text/plain", "text/csv",
]);

function starts(bytes, values) {
  return values.every((value, index) => bytes[index] === value);
}

/**
 * Conservative byte-signature validation for supported upload formats.
 * This is format identification, not malware scanning or content sanitization.
 */
export function sniff(bytes, declared) {
  if (!(bytes instanceof Uint8Array) || bytes.length === 0 || typeof declared !== "string") return null;
  if (starts(bytes, [0x25,0x50,0x44,0x46,0x2d])) return "application/pdf";
  if (starts(bytes, [0xff,0xd8,0xff])) return "image/jpeg";
  if (starts(bytes, [0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a])) return "image/png";
  if (bytes.length >= 12 && starts(bytes,[0x52,0x49,0x46,0x46]) &&
      String.fromCharCode(...bytes.slice(8,12)) === "WEBP") return "image/webp";
  if (bytes.length >= 3 && String.fromCharCode(...bytes.slice(0,3)) === "ID3") return "audio/mpeg";
  if (bytes.length >= 2 && bytes[0] === 0xff && (bytes[1] & 0xe0) === 0xe0) return "audio/mpeg";
  if (bytes.length >= 12 && String.fromCharCode(...bytes.slice(4,8)) === "ftyp") {
    return declared === "audio/mp4" ? "audio/mp4" : "video/mp4";
  }
  if (declared === "text/plain" || declared === "text/csv") {
    try {
      const text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
      if (text.includes("\0") || /^\s*<(?:!doctype\s+html|html|script|iframe)\b/i.test(text)) return null;
      return declared;
    } catch { return null; }
  }
  // ZIP-based office/EPUB containers require archive-entry inspection; fail closed.
  return null;
}
