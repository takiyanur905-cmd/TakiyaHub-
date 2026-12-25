export const MAX_BYTES = 50 * 1024 * 1024;
export const ALLOWED = new Set([
  "application/pdf", "image/jpeg", "image/png", "image/webp",
  "audio/mpeg", "audio/mp4", "video/mp4", "text/plain", "text/csv",
]);

/**
 * Read a request stream with a hard byte ceiling before allocating the final buffer.
 * Cancels the source immediately when the next chunk would exceed the limit.
 */
export async function readBodyBounded(stream, maxBytes) {
  if (!stream || typeof stream.getReader !== "function" ||
      !Number.isSafeInteger(maxBytes) || maxBytes < 0) {
    throw new TypeError("A readable stream and non-negative byte limit are required");
  }
  const reader = stream.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!(value instanceof Uint8Array)) throw new TypeError("Request stream must yield bytes");
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new Error("Request body too large");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
}

function starts(bytes, values) {
  return values.every((value, index) => bytes[index] === value);
}

function ascii4(bytes, offset) {
  return String.fromCharCode(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3]);
}

/**
 * Classify an ISO-BMFF ftyp box conservatively. Audio MIME is accepted only
 * when an explicit M4A-family brand is present; ambiguous audio/video branding
 * and malformed/truncated boxes fail closed.
 */
function sniffMp4(bytes) {
  if (bytes.length < 16 || ascii4(bytes, 4) !== "ftyp") return null;
  const boxSize = bytes[0] * 0x1000000 + bytes[1] * 0x10000 + bytes[2] * 0x100 + bytes[3];
  if (boxSize < 16 || boxSize > bytes.length || boxSize % 4 !== 0) return null;

  const brands = [ascii4(bytes, 8)];
  for (let offset = 16; offset < boxSize; offset += 4) brands.push(ascii4(bytes, offset));

  const audioBrands = new Set(["M4A ", "M4B ", "M4P ", "F4A ", "F4B "]);
  const videoBrands = new Set(["M4V ", "avc1", "mp4v", "3gp4", "3gp5", "3g2a", "qt  "]);
  const hasAudio = brands.some(brand => audioBrands.has(brand));
  const hasVideo = brands.some(brand => videoBrands.has(brand));
  if (hasAudio && hasVideo) return null;
  return hasAudio ? "audio/mp4" : "video/mp4";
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
  if (bytes.length >= 8 && ascii4(bytes, 4) === "ftyp") return sniffMp4(bytes);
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
