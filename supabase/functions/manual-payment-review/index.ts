import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Max-Age": "600",
  "Vary": "Origin",
};

function response(status: number, body: Record<string, unknown>, cors: Record<string, string>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

async function readJson(req: Request, maxBytes = 4096): Promise<Record<string, unknown> | null> {
  const declared = Number(req.headers.get("content-length") || "0");
  if (Number.isFinite(declared) && declared > maxBytes) return null;
  const reader = req.body?.getReader();
  if (!reader) return null;
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) return null;
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  try {
    const value = JSON.parse(new TextDecoder().decode(bytes));
    return value && typeof value === "object" && !Array.isArray(value) ? value : null;
  } catch { return null; }
}

Deno.serve(async (req: Request) => {
  const configuredOrigin = Deno.env.get("FRONTEND_URL")?.replace(/\/+$/, "");
  const origin = req.headers.get("Origin")?.replace(/\/+$/, "");
  if (!configuredOrigin || !origin || origin !== configuredOrigin) {
    return new Response("Origin not allowed", { status: 403, headers: { "Cache-Control": "no-store" } });
  }
  const cors = { ...corsHeaders, "Access-Control-Allow-Origin": configuredOrigin };
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return response(405, { error: "Method not allowed" }, cors);

  const authorization = req.headers.get("Authorization") || "";
  const token = authorization.match(/^Bearer\s+(.+)$/i)?.[1];
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!token || !url || !anonKey || !serviceKey) {
    return response(401, { error: "Authenticated admin session required" }, cors);
  }

  const body = await readJson(req);
  if (!body || body.action !== "review" ||
      typeof body.submission_id !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.submission_id) ||
      typeof body.approve !== "boolean" ||
      (body.note !== undefined && typeof body.note !== "string")) {
    return response(400, { error: "Invalid review request" }, cors);
  }

  const authClient = createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: authData, error: authError } = await authClient.auth.getUser(token);
  if (authError || !authData.user) return response(401, { error: "Invalid admin session" }, cors);

  const admin = createClient(url, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: profile, error: profileError } = await admin
    .from("profiles").select("id,role,is_active")
    .eq("id", authData.user.id).maybeSingle();
  if (profileError || profile?.role !== "admin" || profile.is_active !== true) {
    return response(403, { error: "Active admin permission required" }, cors);
  }

  const note = typeof body.note === "string" ? body.note.trim().slice(0, 500) : null;
  const { data: paymentId, error } = await admin.rpc("review_manual_payment", {
    p_submission_id: body.submission_id,
    p_admin_id: authData.user.id,
    p_approve: body.approve,
    p_note: note,
  });
  if (error) {
    return response(409, { error: "Manual payment review could not be completed" }, cors);
  }
  return response(200, { success: true, payment_id: paymentId ?? null }, cors);
});
