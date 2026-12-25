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
 * Conservative CSV structure validation. This does not neutralize spreadsheet formulas.
 * Requires closed quotes, valid escaped quotes, and consistent column counts.
 */
function isStrictCsv(input) {
  const text = input.replace(/^\\uFEFF/, "");
  if (!text.length || /\\r(?!\\n)/.test(text)) return false;
  let rows = 0, columns = null, rowColumns = 1;
  let inQuotes = false, afterQuote = false, fieldStart = true, rowHasData = false;
  let fieldHasFormulaPrefix = false, fieldHasNonWhitespace = false;
  const appendFieldChar = (ch) => {
    if (fieldHasNonWhitespace || /\\s/u.test(ch)) return;
    fieldHasNonWhitespace = true;
    if (ch === "=" || ch === "+" || ch === "-" || ch === "@") fieldHasFormulaPrefix = true;
  };
  const resetField = () => {
    fieldHasFormulaPrefix = false;
    fieldHasNonWhitespace = false;
  };
  const finishField = () => !fieldHasFormulaPrefix;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"') {
        if (text[i + 1] === '"') { appendFieldChar('"'); i += 1; }
        else { inQuotes = false; afterQuote = true; }
      } else appendFieldChar(ch);
      continue;
    }
    if (afterQuote) {
      if (ch === ',') {
        if (!finishField()) return false;
        rowColumns += 1; afterQuote = false; fieldStart = true; rowHasData = true; resetField(); continue;
      }
      if (ch === '\\n' || (ch === '\\r' && text[i + 1] === '\\n')) {
        if (!finishField()) return false;
        if (ch === '\\r') i += 1;
        if (columns !== null && rowColumns !== columns) return false;
        if (columns === null) columns = rowColumns;
        rows += 1; rowColumns = 1; afterQuote = false; fieldStart = true; rowHasData = false; resetField(); continue;
      }
      return false;
    }
    if (ch === '"') {
      if (!fieldStart) return false;
      inQuotes = true; fieldStart = false; rowHasData = true; continue;
    }
    if (ch === ',') {
      if (!finishField()) return false;
      rowColumns += 1; fieldStart = true; rowHasData = true; resetField(); continue;
    }
    if (ch === '\\n' || (ch === '\\r' && text[i + 1] === '\\n')) {
      if (!finishField()) return false;
      if (ch === '\\r') i += 1;
      if (columns !== null && rowColumns !== columns) return false;
      if (columns === null) columns = rowColumns;
      rows += 1; rowColumns = 1; fieldStart = true; rowHasData = false; resetField(); continue;
    }
    if (ch === '\\r') return false;
    appendFieldChar(ch);
    fieldStart = false; rowHasData = true;
  }
  if (inQuotes) return false;
  if (rowHasData || rowColumns > 1 || afterQuote) {
    if (!finishField()) return false;
    if (columns !== null && rowColumns !== columns) return false;
    if (columns === null) columns = rowColumns;
    rows += 1;
  }
  return rows >= 1 && columns >= 1;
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
      // Permit TAB/LF/CR only among C0 controls; reject DEL and C1 controls.
      if (/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/u.test(text)) return null;
      // Reject active markup anywhere, including after a BOM or benign prefix.
      if (/<\s*(?:!doctype\s+html|html|head|body|script|iframe|object|embed|svg|math)\b/i.test(text)) return null;
      if (declared === "text/csv" && !isStrictCsv(text)) return null;
      return declared;
    } catch { return null; }
  }
  // ZIP-based office/EPUB containers require archive-entry inspection; fail closed.
  return null;
}
