const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const BUCKET = "takiya-product-files";
const URL_TTL_SECONDS = 60;
const MAX_SCAN_AGE_MS = 24 * 60 * 60 * 1000;
const MAX_SIGNATURE_AGE_MS = 7 * 24 * 60 * 60 * 1000;

export function isFreshSignatureDatabase(value: unknown, now = Date.now()): boolean {
  if (typeof value !== "string") return false;
  // Worker attestations store: <ClamAV daily database number>/<ISO-8601 database date>.
  const match = /^\\d{1,12}\\/(\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}(?:\\.\\d{1,3})?Z)$/.exec(value);
  if (!match) return false;
  const timestamp = Date.parse(match[1]);
  if (!Number.isFinite(timestamp)) return false;
  // Date.parse can normalize impossible dates (for example, February 31).
  // Require an exact UTC round-trip before trusting the signature timestamp.
  const fraction = match[1].match(/\\.(\\d{1,3})Z$/)?.[1] ?? "";
  const canonical = `${match[1].slice(0, 19)}.${fraction.padEnd(3, "0")}Z`;
  if (new Date(timestamp).toISOString() !== canonical) return false;
  return timestamp <= now + 5 * 60 * 1000 && now - timestamp <= MAX_SIGNATURE_AGE_MS;
}
const MAX_FILE_BYTES = 50 * 1024 * 1024;
const ALLOWED_MIME_TYPES = new Set([
  "application/pdf", "image/jpeg", "image/png", "image/webp",
  "audio/mpeg", "audio/mp4", "video/mp4", "text/plain", "text/csv",
]);

function corsHeaders(req: Request, allowedOrigin: string | null): Headers {
  const headers = new Headers({ "Content-Type": "application/json", "Cache-Control": "no-store", "Vary": "Origin" });
  if (allowedOrigin && req.headers.get("Origin") === allowedOrigin) {
    headers.set("Access-Control-Allow-Origin", allowedOrigin);
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, x-client-info");
    headers.set("Access-Control-Max-Age", "600");
  }
  return headers;
}

function json(req: Request, status: number, body: Record<string, unknown>, origin: string | null) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders(req, origin) });
}

function configuredOrigin(value: string | undefined): string | null {
  if (!value) return null;
  try {
    const parsed = new URL(value);
    return parsed.origin === value && (parsed.protocol === "https:" || parsed.hostname === "localhost") ? value : null;
  } catch { return null; }
}

async function boundedJson(req: Request, maxBytes = 1024): Promise<Record<string, unknown>> {
  const declared = Number(req.headers.get("Content-Length") || "0");
  if (declared > maxBytes) throw new Error("too_large");
  if (!req.body) throw new Error("invalid_json");
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) { await reader.cancel(); throw new Error("too_large"); }
      chunks.push(value);
    }
  } finally { reader.releaseLock(); }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("invalid_json");
  return parsed as Record<string, unknown>;
}

async function fingerprint(file: Record<string, unknown>, object: Record<string, unknown>): Promise<string> {
  const stable = JSON.stringify({
    bucket_id: file.bucket_id, object_path: file.object_path,
    storage_object_id: object.id, storage_updated_at: object.updated_at,
    metadata: object.metadata, mime_type: file.mime_type, byte_size: file.byte_size,
  });
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(stable));
  return Array.from(new Uint8Array(digest)).map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

export function createHandler(clientFactory: (...args: any[]) => any, getEnv: (key: string) => string | undefined) {
  return async (req: Request): Promise<Response> => {
    // GitHub Pages serves this repository from this stable HTTPS origin.
    // Keep the CORS allowlist explicit; it is not a secret or runtime setting.
    const origin = configuredOrigin("https://takiyanur905-cmd.github.io");
    if (!origin) return json(req, 503, { error: "Download service is not configured" }, null);
    if (req.headers.get("Origin") !== origin) return json(req, 403, { error: "Origin not allowed" }, null);
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders(req, origin) });
    if (req.method !== "POST") return json(req, 405, { error: "Method not allowed" }, origin);
    if (!/^application\/json(?:\s*;|$)/i.test(req.headers.get("Content-Type") || "")) {
      return json(req, 415, { error: "Content-Type must be application/json" }, origin);
    }
    const authorization = req.headers.get("Authorization");
    if (!authorization?.startsWith("Bearer ")) return json(req, 401, { error: "Authentication required" }, origin);

    const url = getEnv("SUPABASE_URL");
    const anon = getEnv("SUPABASE_ANON_KEY");
    const service = getEnv("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anon || !service) return json(req, 503, { error: "Download service is not configured" }, origin);

    const caller = clientFactory(url, anon, { global: { headers: { Authorization: authorization } } });
    const admin = clientFactory(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: authData, error: authError } = await caller.auth.getUser();
    if (authError || !authData?.user) return json(req, 401, { error: "Invalid session" }, origin);

    // Keep transfers disabled by default. A deliberate, exact "true" is required
    // in the Edge Function environment after the complete Release Gate passes.
    if (getEnv("DIGITAL_FILE_TRANSFER_ENABLED") !== "true") {
      return json(req, 423, { error: "Digital file transfers are not enabled" }, origin);
    }

    let body: Record<string, unknown>;
    try { body = await boundedJson(req); }
    catch (error) {
      return json(req, error instanceof Error && error.message === "too_large" ? 413 : 400,
        { error: error instanceof Error && error.message === "too_large" ? "Request body too large" : "Invalid JSON object" }, origin);
    }
    if (typeof body.product_id !== "string" || !UUID.test(body.product_id)) {
      return json(req, 400, { error: "A valid product_id is required" }, origin);
    }

    // Resolve entitlement using the caller's JWT; the service-role client must
    // never decide which customer is entitled based only on a supplied user ID.
    const entitled = await caller.rpc("get_entitled_product_file", { p_product_id: body.product_id });
    if (entitled.error || !Array.isArray(entitled.data) || entitled.data.length === 0) {
      return json(req, 404, { error: "No paid entitlement or downloadable file is available" }, origin);
    }
    const file = entitled.data[0] as Record<string, unknown>;
    if (entitled.data.some((candidate: Record<string, unknown>) =>
      candidate.bucket_id !== file.bucket_id || candidate.object_path !== file.object_path ||
      candidate.mime_type !== file.mime_type || candidate.byte_size !== file.byte_size)) {
      return json(req, 409, { error: "Entitled file metadata is inconsistent" }, origin);
    }
    if (file.bucket_id !== BUCKET || typeof file.object_path !== "string" ||
        !file.object_path.startsWith(body.product_id + "/") ||
        file.object_path.split("/").length !== 2 ||
        file.object_path.split("/").some((part: string) => !part || part === "." || part === "..") ||
        typeof file.original_name !== "string" || file.original_name.length < 1 || file.original_name.length > 255 ||
        /[\\/\r\n\u0000-\u001f]/.test(file.original_name) || typeof file.mime_type !== "string" ||
        !Number.isSafeInteger(Number(file.byte_size)) || Number(file.byte_size) < 1 ||
        Number(file.byte_size) > MAX_FILE_BYTES || !ALLOWED_MIME_TYPES.has(file.mime_type)) {
      return json(req, 409, { error: "Entitled file metadata is invalid" }, origin);
    }

    const { data: object, error: objectError } = await admin.schema("storage").from("objects")
      .select("id,updated_at,metadata").eq("bucket_id", BUCKET).eq("name", file.object_path).maybeSingle();
    if (objectError || !object?.id || !object.updated_at) {
      return json(req, 404, { error: "Private product file is unavailable" }, origin);
    }

    // Malware scan evidence is a separate, trusted gate from byte/MIME validation.
    // It must match this exact immutable Storage object version. Missing, stale,
    // infected, errored, or malformed evidence fails closed before any grant/URL.
    const { data: scan, error: scanError } = await admin.from("product_file_malware_scans")
      .select("scan_status,sha256_hex,byte_size,storage_object_id,storage_object_updated_at,scanner_engine,scanner_version,signature_db_version,scanned_at")
      .eq("product_id", body.product_id).eq("object_path", file.object_path)
      .eq("storage_object_id", object.id).eq("storage_object_updated_at", object.updated_at)
      .maybeSingle();
    if (scanError || !scan || scan.scan_status !== "clean" ||
        typeof scan.sha256_hex !== "string" || !/^[0-9a-f]{64}$/.test(scan.sha256_hex) ||
        Number(scan.byte_size) !== Number(file.byte_size) ||
        scan.storage_object_id !== object.id || scan.storage_object_updated_at !== object.updated_at ||
        typeof scan.scanner_engine !== "string" || !scan.scanner_engine.trim() ||
        typeof scan.scanner_version !== "string" || !scan.scanner_version.trim() ||
        !isFreshSignatureDatabase(scan.signature_db_version) ||
        typeof scan.scanned_at !== "string" || !Number.isFinite(Date.parse(scan.scanned_at)) ||
        Date.parse(scan.scanned_at) > Date.now() + 5 * 60 * 1000 ||
        Date.now() - Date.parse(scan.scanned_at) > MAX_SCAN_AGE_MS) {
      return json(req, 423, { error: "File is not cleared by the malware scanner" }, origin);
    }

    // Find a paid order item belonging to this authenticated customer. The
    // trusted RPC below re-locks the order/item and rechecks payment/refund state.
    const { data: items, error: itemsError } = await admin.from("order_items")
      .select("id,order_id").eq("product_id", body.product_id)
      .eq("delivery_type_snapshot", "digital_file").limit(100);
    if (itemsError || !Array.isArray(items) || items.length === 0) {
      return json(req, 404, { error: "No paid order item is available" }, origin);
    }

    const eligibleItems: { id: string; order_id: string }[] = [];
    for (const item of items) {
      const { data: order, error: orderError } = await admin.from("orders")
        .select("id,customer_id,status").eq("id", item.order_id).maybeSingle();
      if (!orderError && order && order.customer_id === authData.user.id &&
          ["paid", "processing", "completed"].includes(order.status)) eligibleItems.push(item);
    }
    if (eligibleItems.length === 0) {
      return json(req, 403, { error: "Download entitlement changed or access is blocked" }, origin);
    }

    const requestId = crypto.randomUUID();
    const fileFingerprint = await fingerprint(file, object);
    // Record the immutable access grant before releasing the URL. The database
    // RPC re-locks the order/item and rechecks payment/refund state. If every
    // candidate fails, the signed URL is discarded and never returned.
    let grantRecorded = false;
    for (const item of eligibleItems) {
      const grant = await admin.rpc("record_digital_access_grant", {
        p_order_item_id: item.id,
        p_backend_request_id: requestId,
        p_file_version_fingerprint: fileFingerprint,
      });
      if (!grant.error && grant.data) { grantRecorded = true; break; }
    }
    if (!grantRecorded) return json(req, 403, { error: "Download entitlement changed or access is blocked" }, origin);

    // Do not even mint a bearer URL until the access grant has been committed.
    const signed = await admin.storage.from(BUCKET).createSignedUrl(file.object_path, URL_TTL_SECONDS, {
      download: file.original_name,
    });
    if (signed.error || !signed.data?.signedUrl) {
      return json(req, 503, { error: "Could not prepare a private download" }, origin);
    }

    return json(req, 200, {
      download_url: signed.data.signedUrl,
      expires_in_seconds: URL_TTL_SECONDS,
      access_grant_recorded: true,
    }, origin);
  };
}
