import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { inspectZipContainer } from "../_shared/bounded-zip-inspector.mjs";

const MAX_BYTES = 50 * 1024 * 1024;
const MAX_ZIP_BYTES = 20 * 1024 * 1024;
const ALLOWED = new Set([
  "application/pdf", "image/jpeg", "image/png", "image/webp",
  "audio/mpeg", "audio/mp4", "video/mp4", "text/plain", "text/csv",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  "application/epub+zip",
]);

function starts(b: Uint8Array, values: number[]) {
  return values.every((v, i) => b[i] === v);
}
function sniff(bytes: Uint8Array, declared: string): string | null {
  if (starts(bytes, [0x25,0x50,0x44,0x46,0x2d])) return "application/pdf";
  if (bytes.length >= 4 && starts(bytes, [0x50,0x4b,0x03,0x04]) &&
      ["application/vnd.openxmlformats-officedocument.wordprocessingml.document",
       "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
       "application/vnd.openxmlformats-officedocument.presentationml.presentation",
       "application/epub+zip"].includes(declared)) return declared;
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
  // Other archive/container formats remain unsupported.
  return null;
}

async function readBodyBounded(req: Request, maxBytes: number): Promise<string> {
  const reader = req.body?.getReader();
  if (!reader) return "";
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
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

function response(req: Request, body: string, status: number, allowedOrigin: string | null) {
  const headers = new Headers({ "Content-Type": "text/plain; charset=utf-8", "Vary": "Origin" });
  if (allowedOrigin && req.headers.get("Origin") === allowedOrigin) {
    headers.set("Access-Control-Allow-Origin", allowedOrigin);
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info");
    headers.set("Access-Control-Max-Age", "600");
  }
  return new Response(status === 204 ? null : body, { status, headers });
}

Deno.serve(async (req) => {
  const configuredOrigin = Deno.env.get("ALLOWED_ORIGIN");
  let allowedOrigin: string | null = null;
  try {
    if (configuredOrigin) {
      const parsed = new URL(configuredOrigin);
      if (parsed.origin === configuredOrigin && (parsed.protocol === "https:" || parsed.hostname === "localhost")) {
        allowedOrigin = configuredOrigin;
      }
    }
  } catch { /* Invalid or absent allowlist fails closed below. */ }
  if (!allowedOrigin) return response(req, "Server origin allowlist unavailable", 503, null);
  if (req.headers.get("Origin") !== allowedOrigin) return response(req, "Origin not allowed", 403, null);
  if (req.method === "OPTIONS") return response(req, "", 204, allowedOrigin);
  if (req.method !== "POST") return response(req, "Method not allowed", 405, allowedOrigin);
  if (!/^application\/json(?:\s*;|$)/i.test(req.headers.get("Content-Type") || "")) {
    return response(req, "Content-Type must be application/json", 415, allowedOrigin);
  }
  const declaredLength = Number(req.headers.get("Content-Length") || "0");
  if (declaredLength > 1024) return response(req, "Request body too large", 413, allowedOrigin);
  const authorization = req.headers.get("Authorization");
  if (!authorization) return response(req, "Authentication required", 401, allowedOrigin);
  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return response(req, "Server configuration unavailable", 503, allowedOrigin);

  const userClient = createClient(url, anon, { global: { headers: { Authorization: authorization } } });
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return response(req, "Invalid session", 401, allowedOrigin);

  let body: { product_id?: string };
  try {
    const rawBody = await readBodyBounded(req, 1024);
    const parsed: unknown = JSON.parse(rawBody);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return response(req, "Invalid request body", 400, allowedOrigin);
    }
    body = parsed as { product_id?: string };
  } catch (error) {
    if (error instanceof Error && error.message === "Request body too large") {
      return response(req, "Request body too large", 413, allowedOrigin);
    }
    return response(req, "Invalid JSON", 400, allowedOrigin);
  }
  if (typeof body.product_id !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.product_id)) {
    return response(req, "Invalid product_id", 400, allowedOrigin);
  }

  const { data: file, error: fileError } = await admin.from("product_files")
    .select("product_id,bucket_id,object_path,mime_type,byte_size,uploaded_by")
    .eq("product_id", body.product_id).maybeSingle();
  if (fileError || !file) return response(req, "Product file not found", 404, allowedOrigin);
  if (file.uploaded_by !== authData.user.id) return response(req, "Forbidden", 403, allowedOrigin);

  const { data: product } = await admin.from("products")
    .select("seller_id,delivery_type,status").eq("id", body.product_id).maybeSingle();
  const { data: seller } = await admin.from("profiles")
    .select("role,is_active").eq("id", authData.user.id).maybeSingle();
  if (!product || product.seller_id !== authData.user.id || product.delivery_type !== "digital_file" ||
      !["draft","pending_review","rejected"].includes(product.status) ||
      seller?.role !== "seller" || seller?.is_active !== true) {
    return response(req, "Active owner of an editable digital listing required", 403, allowedOrigin);
  }

  const archiveKind = file.mime_type === "application/vnd.openxmlformats-officedocument.wordprocessingml.document" ? "docx" :
    file.mime_type === "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" ? "xlsx" :
    file.mime_type === "application/vnd.openxmlformats-officedocument.presentationml.presentation" ? "pptx" :
    file.mime_type === "application/epub+zip" ? "epub" : null;
  // Keep ZIP package handling fail-closed until Edge runtime security evidence
  // is available. Reject before any Storage metadata lookup, download, or byte allocation.
  if (archiveKind && Deno.env.get("ENABLE_BOUNDED_ZIP_VALIDATION") !== "true") {
    return response(req, "ZIP package validation is not enabled pending Edge runtime security evidence", 422, allowedOrigin);
  }
  // ZIP packages have a stricter 20 MiB budget than other supported files.
  // Reject using trusted file metadata before downloading the object or allocating
  // its ArrayBuffer; verify the actual Blob size again after download.
  if (archiveKind && Number(file.byte_size) > MAX_ZIP_BYTES) {
    return response(req, "ZIP package exceeds the 20 MiB validation limit", 422, allowedOrigin);
  }

  const { data: before, error: beforeError } = await admin.schema("storage").from("objects")
    .select("updated_at,metadata").eq("bucket_id", file.bucket_id).eq("name", file.object_path).maybeSingle();
  if (beforeError || !before?.updated_at) return response(req, "Storage object version unavailable", 409, allowedOrigin);
  const { data: blob, error: downloadError } = await admin.storage.from(file.bucket_id).download(file.object_path);
  if (downloadError || !blob) return response(req, "Private object unavailable", 404, allowedOrigin);
  if (blob.size < 1 || blob.size > (archiveKind ? MAX_ZIP_BYTES : MAX_BYTES) || blob.size !== Number(file.byte_size)) {
    return response(req, "Stored file size mismatch or limit exceeded", 422, allowedOrigin);
  }
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const { data: after, error: afterError } = await admin.schema("storage").from("objects")
    .select("updated_at,metadata").eq("bucket_id", file.bucket_id).eq("name", file.object_path).maybeSingle();
  if (afterError || !after?.updated_at || after.updated_at !== before.updated_at ||
      JSON.stringify(after.metadata) !== JSON.stringify(before.metadata)) {
    return response(req, "Storage object changed during validation; retry upload", 409, allowedOrigin);
  }
  const detected = sniff(bytes, file.mime_type);
  if (!detected || !ALLOWED.has(detected) || detected !== file.mime_type) {
    return response(req, "File content does not match a supported safe format", 422, allowedOrigin);
  }

  if (archiveKind) {
    try {
      await inspectZipContainer(bytes, archiveKind, {
        maxArchiveBytes: 20 * 1024 * 1024,
        maxEntries: 128,
        maxNameBytes: 240,
        maxEntryBytes: 8 * 1024 * 1024,
        maxTotalBytes: 20 * 1024 * 1024,
        maxCompressionRatio: 50,
      });
    } catch {
      return response(req, "ZIP package failed bounded structural and format validation", 422, allowedOrigin);
    }
  }

  const digest = await crypto.subtle.digest("SHA-256", bytes);
  const hash = Array.from(new Uint8Array(digest)).map(x => x.toString(16).padStart(2,"0")).join("");
  const { error: recordError } = await admin.rpc("record_product_file_content_validation", {
    p_product_id: file.product_id,
    p_object_path: file.object_path,
    p_detected_mime_type: detected,
    p_byte_size: bytes.byteLength,
    p_sha256_hex: hash,
    p_storage_updated_at: before.updated_at,
  });
  if (recordError) return response(req, "Validation evidence could not be stored", 409, allowedOrigin);
  return new Response(JSON.stringify({ validated: true, detected_mime_type: detected, byte_size: bytes.byteLength, sha256: hash }), { status: 200, headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": allowedOrigin, "Vary": "Origin" } });
});
