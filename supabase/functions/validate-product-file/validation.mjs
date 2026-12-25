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
  if (bytes.length >= 16 && String.fromCharCode(...bytes.slice(4,8)) === "ftyp") {
    // ISO-BMFF ftyp layout: size, type, major_brand, minor_version, compatible_brands.
    // minor_version is a 32-bit integer, never a format brand.
    const boxSize = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength).getUint32(0);
    if (boxSize < 16 || boxSize > bytes.length || (boxSize - 16) % 4 !== 0) return null;
    const brands = [String.fromCharCode(...bytes.slice(8, 12))];
    for (let offset = 16; offset < boxSize; offset += 4) {
      brands.push(String.fromCharCode(...bytes.slice(offset, offset + 4)));
    }
    const audioBrands = new Set(["M4A ", "M4B ", "M4P ", "F4A ", "F4B "]);
    const videoBrands = new Set(["avc1", "M4V ", "M4VH", "M4VP", "mp41", "mp42", "3gp4", "3gp5", "3g2a", "qt  "]);
    const hasAudioBrand = brands.some(brand => audioBrands.has(brand));
    const hasVideoBrand = brands.some(brand => videoBrands.has(brand));
    if (declared === "audio/mp4" && hasAudioBrand && !hasVideoBrand) return "audio/mp4";
    if (declared === "video/mp4" && hasVideoBrand && !hasAudioBrand) return "video/mp4";
    return null;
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
