import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const MAX_BYTES = 50 * 1024 * 1024;
const ALLOWED = new Set([
  "application/pdf", "image/jpeg", "image/png", "image/webp",
  "audio/mpeg", "audio/mp4", "video/mp4", "text/plain", "text/csv",
]);

function starts(b: Uint8Array, values: number[]) {
  return values.every((v, i) => b[i] === v);
}
function sniff(bytes: Uint8Array, declared: string): string | null {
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
  // ZIP-based office/EPUB containers require archive-entry inspection; fail closed
  // rather than trusting a PK signature or the browser-supplied MIME type.
  return null;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const authorization = req.headers.get("Authorization");
  if (!authorization) return new Response("Authentication required", { status: 401 });
  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return new Response("Server configuration unavailable", { status: 503 });

  const userClient = createClient(url, anon, { global: { headers: { Authorization: authorization } } });
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return new Response("Invalid session", { status: 401 });

  let body: { product_id?: string };
  try { body = await req.json(); } catch { return new Response("Invalid JSON", { status: 400 }); }
  if (!body.product_id || !/^[0-9a-f-]{36}$/i.test(body.product_id)) {
    return new Response("Invalid product_id", { status: 400 });
  }

  const { data: file, error: fileError } = await admin.from("product_files")
    .select("product_id,bucket_id,object_path,mime_type,byte_size,uploaded_by")
    .eq("product_id", body.product_id).maybeSingle();
  if (fileError || !file) return new Response("Product file not found", { status: 404 });
  if (file.uploaded_by !== authData.user.id) return new Response("Forbidden", { status: 403 });

  const { data: product } = await admin.from("products")
    .select("seller_id,delivery_type,status").eq("id", body.product_id).maybeSingle();
  const { data: seller } = await admin.from("profiles")
    .select("role,is_active").eq("id", authData.user.id).maybeSingle();
  if (!product || product.seller_id !== authData.user.id || product.delivery_type !== "digital_file" ||
      !["draft","pending_review","rejected"].includes(product.status) ||
      seller?.role !== "seller" || seller?.is_active !== true) {
    return new Response("Active owner of an editable digital listing required", { status: 403 });
  }

  const { data: blob, error: downloadError } = await admin.storage.from(file.bucket_id).download(file.object_path);
  if (downloadError || !blob) return new Response("Private object unavailable", { status: 404 });
  if (blob.size < 1 || blob.size > MAX_BYTES || blob.size !== Number(file.byte_size)) {
    return new Response("Stored file size mismatch or limit exceeded", { status: 422 });
  }
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const detected = sniff(bytes, file.mime_type);
  if (!detected || !ALLOWED.has(detected) || detected !== file.mime_type) {
    return new Response("File content does not match a supported safe format", { status: 422 });
  }

  const digest = await crypto.subtle.digest("SHA-256", bytes);
  const hash = Array.from(new Uint8Array(digest)).map(x => x.toString(16).padStart(2,"0")).join("");
  const { error: recordError } = await admin.rpc("record_product_file_content_validation", {
    p_product_id: file.product_id,
    p_object_path: file.object_path,
    p_detected_mime_type: detected,
    p_byte_size: bytes.byteLength,
    p_sha256_hex: hash,
  });
  if (recordError) return new Response("Validation evidence could not be stored", { status: 409 });
  return Response.json({ validated: true, detected_mime_type: detected, byte_size: bytes.byteLength, sha256: hash });
});
