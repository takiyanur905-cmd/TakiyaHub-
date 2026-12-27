import { ALLOWED, MAX_BYTES, readBodyBounded, sniff } from "./validation.mjs";

function response(req: Request, body: string, status: number, allowedOrigin: string | null) {
  const headers = new Headers({ "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store", "Vary": "Origin" });
  if (allowedOrigin && req.headers.get("Origin") === allowedOrigin) {
    headers.set("Access-Control-Allow-Origin", allowedOrigin);
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info");
    headers.set("Access-Control-Max-Age", "600");
  }
  return new Response(status === 204 ? null : body, { status, headers });
}

export function createHandler(clientFactory: (...args: any[]) => any, getEnv: (key: string) => string | undefined) {
  return async (req: Request) => {
  const configuredOrigin = getEnv("ALLOWED_ORIGIN");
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
  const url = getEnv("SUPABASE_URL");
  const anon = getEnv("SUPABASE_ANON_KEY");
  const service = getEnv("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return response(req, "Server configuration unavailable", 503, allowedOrigin);

  const userClient = clientFactory(url, anon, { global: { headers: { Authorization: authorization } } });
  const admin = clientFactory(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return response(req, "Invalid session", 401, allowedOrigin);

  let body: { product_id?: string };
  try {
    const rawBody = await readBodyBounded(req.body, 1024);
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
  // Never let the service-role client read an arbitrary bucket/object referenced by seller metadata.
  // A seller's object must live in the dedicated private bucket under that seller-owned product ID.
  const pathSegments = typeof file.object_path === "string" ? file.object_path.split("/") : [];
  if (file.bucket_id !== "takiya-product-files" ||
      typeof file.object_path !== "string" ||
      !file.object_path.startsWith(`${body.product_id}/`) ||
      pathSegments.length !== 2 || pathSegments.some((segment: string) => !segment || segment === "." || segment === "..")) {
    return response(req, "Product file must be inside its dedicated private product folder", 403, allowedOrigin);
  }

  const { data: product } = await admin.from("products")
    .select("seller_id,delivery_type,status").eq("id", body.product_id).maybeSingle();
  const { data: seller } = await admin.from("profiles")
    .select("role,is_active").eq("id", authData.user.id).maybeSingle();
  if (!product || product.seller_id !== authData.user.id || product.delivery_type !== "digital_file" ||
      !["draft","pending_review","rejected"].includes(product.status) ||
      seller?.role !== "seller" || seller?.is_active !== true) {
    return response(req, "Active owner of an editable digital listing required", 403, allowedOrigin);
  }

  const { data: before, error: beforeError } = await admin.schema("storage").from("objects")
    .select("id,metadata,updated_at").eq("bucket_id", file.bucket_id).eq("name", file.object_path).maybeSingle();
  if (beforeError || !before?.id) return response(req, "Storage object version unavailable", 409, allowedOrigin);
  const { data: blob, error: downloadError } = await admin.storage.from(file.bucket_id).download(file.object_path);
  if (downloadError || !blob) return response(req, "Private object unavailable", 404, allowedOrigin);
  if (blob.size < 1 || blob.size > MAX_BYTES || blob.size !== Number(file.byte_size)) {
    return response(req, "Stored file size mismatch or limit exceeded", 422, allowedOrigin);
  }
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const { data: after, error: afterError } = await admin.schema("storage").from("objects")
    .select("id,metadata,updated_at").eq("bucket_id", file.bucket_id).eq("name", file.object_path).maybeSingle();
  if (afterError || !after?.id || after.id !== before.id ||
      JSON.stringify(after.metadata) !== JSON.stringify(before.metadata) ||
      after.updated_at !== before.updated_at) {
    return response(req, "Storage object changed during validation; retry upload", 409, allowedOrigin);
  }
  const detected = sniff(bytes, file.mime_type);
  if (!detected || !ALLOWED.has(detected) || detected !== file.mime_type) {
    return response(req, "File content does not match a supported safe format", 422, allowedOrigin);
  }

  const digest = await crypto.subtle.digest("SHA-256", bytes);
  const hash = Array.from(new Uint8Array(digest)).map(x => x.toString(16).padStart(2,"0")).join("");
  const { error: recordError } = await admin.rpc("record_product_file_content_validation", {
    p_product_id: file.product_id,
    p_object_path: file.object_path,
    p_detected_mime_type: detected,
    p_byte_size: bytes.byteLength,
    p_sha256_hex: hash,
    p_storage_object_id: before.id,
    p_storage_object_updated_at: before.updated_at,
  });
  if (recordError) return response(req, "Validation evidence could not be stored", 409, allowedOrigin);
  return new Response(JSON.stringify({ validated: true, detected_mime_type: detected, byte_size: bytes.byteLength, sha256: hash }), { status: 200, headers: { "Content-Type": "application/json", "Cache-Control": "no-store", "Access-Control-Allow-Origin": allowedOrigin, "Vary": "Origin" } });
};
}

