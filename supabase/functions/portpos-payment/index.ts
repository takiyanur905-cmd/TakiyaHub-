import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { createHash } from "node:crypto";
import { invoiceResponseRaceOutcome, isAllowedCheckoutUrl, isIpnAttemptEligible, majorToMinor, minorToMajor, parseBoundedObjectJson, safeString } from "./portpos.ts";

type Mode = "sandbox" | "live";
type Billing = {
  name: string; email: string; phone: string;
  address: { street: string; city: string; state: string; zipcode: string; country: string };
};

function corsFor(req: Request): Record<string, string> | null {
  const allowed = Deno.env.get("FRONTEND_URL")?.replace(/\/+$/, "");
  const origin = req.headers.get("Origin")?.replace(/\/+$/, "");
  if (!allowed || !origin || origin !== allowed) return null;
  return {
    "Access-Control-Allow-Origin": allowed,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "600",
    "Vary": "Origin",
  };
}

function modeFromEnv(): Mode {
  const mode = Deno.env.get("PORTPOS_MODE");
  if (mode !== "sandbox" && mode !== "live") throw new Error("PORTPOS_MODE must be sandbox or live");
  return mode;
}

function bearerToken(appKey: string, secretKey: string): string {
  const timestamp = Math.floor(Date.now() / 1000).toString();
  const digest = createHash("md5").update(secretKey + timestamp).digest("hex");
  return "Bearer " + btoa(appKey + ":" + digest);
}

function validBilling(value: unknown): value is Billing {
  if (!value || typeof value !== "object") return false;
  const b = value as Record<string, unknown>;
  const a = b.address as Record<string, unknown> | undefined;
  return safeString(b.name, 2, 50) && safeString(b.email, 3, 50) &&
    /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(b.email.trim()) &&
    safeString(b.phone, 9, 15) && !!a &&
    safeString(a.street, 2, 200) && safeString(a.city, 2, 200) &&
    safeString(a.state, 2, 50) && safeString(a.zipcode, 3, 8) &&
    (a.country === "BD" || a.country === "BGD");
}

async function readBoundedBody(req: Request, maxBytes: number): Promise<Uint8Array | null> {
  const declared = Number(req.headers.get("content-length") || "0");
  if (Number.isFinite(declared) && declared > maxBytes) return null;
  if (!req.body) return new Uint8Array();
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const body = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { body.set(chunk, offset); offset += chunk.byteLength; }
  return body;
}

function response(status: number, body: Record<string, unknown>, headers: Record<string, string> = {}) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store", ...headers } });
}

async function portposRequest(url: string, token: string, init: RequestInit = {}) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 15000);
  try {
    const result = await fetch(url, {
      ...init, signal: controller.signal,
      headers: { Authorization: token, Accept: "application/json", ...(init.headers || {}) },
    });
    const body = await result.json().catch(() => null);
    if (!result.ok || !body || typeof body !== "object") throw new Error("PortPos request failed");
    return body as Record<string, any>;
  } finally {
    clearTimeout(timeout);
  }
}

function apiBase(mode: Mode) {
  return mode === "live" ? "https://api.portpos.com/payment/v2" : "https://api-sandbox.portpos.com/payment/v2";
}

async function handleCreateInvoice(req: Request, cors: Record<string, string>) {
  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const appKey = Deno.env.get("PORTPOS_APP_KEY");
  const secretKey = Deno.env.get("PORTPOS_SECRET_KEY");
  if (!url || !anon || !serviceKey || !appKey || !secretKey) {
    return response(503, { error: "Payment service is not configured" }, cors);
  }
  const auth = req.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) return response(401, { error: "Authentication required" }, cors);

  const caller = createClient(url, anon, { global: { headers: { Authorization: auth } } });
  const { data: authData, error: authError } = await caller.auth.getUser();
  if (authError || !authData.user) return response(401, { error: "Invalid session" }, cors);

  const rawBody = await readBoundedBody(req, 16 * 1024);
  if (!rawBody) return response(413, { error: "Checkout request is too large" }, cors);
  let body: Record<string, unknown>;
  try { body = parseBoundedObjectJson(rawBody); } catch { return response(400, { error: "Invalid JSON object" }, cors); }
  if (!safeString(body.order_id, 36, 36) || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.order_id) || !validBilling(body.billing)) {
    return response(400, { error: "A valid order_id and complete billing details are required" }, cors);
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: order, error: orderError } = await admin.from("orders")
    .select("id,order_number,customer_id,status,currency,total_minor")
    .eq("id", body.order_id).maybeSingle();
  if (orderError || !order || order.customer_id !== authData.user.id) {
    return response(404, { error: "Order not found" }, cors);
  }
  if (order.status !== "pending_payment" || order.currency !== "BDT" ||
      !Number.isSafeInteger(order.total_minor) || order.total_minor <= 0) {
    return response(409, { error: "Order is not eligible for payment" }, cors);
  }

  const { data: existing } = await admin.from("portpos_payment_attempts")
    .select("id,invoice_id,checkout_url,status,amount_minor")
    .eq("order_id", order.id).in("status", ["creating", "pending", "needs_review"]).order("created_at", { ascending: false }).limit(1).maybeSingle();
  if (existing?.status === "pending" && existing.checkout_url &&
      existing.amount_minor === order.total_minor && existing.invoice_id) {
    return response(200, { checkout_url: existing.checkout_url, invoice_id: existing.invoice_id, reused: true }, cors);
  }
  if (existing?.status === "creating" || existing?.status === "needs_review") {
    return response(409, { error: "An earlier invoice attempt needs reconciliation; do not create another invoice yet" }, cors);
  }

  // Validate the configured environment before reserving an attempt. Otherwise a
  // missing/invalid mode could strand the order in a permanent "creating" state.
  let mode: Mode;
  try { mode = modeFromEnv(); }
  catch { return response(503, { error: "Payment mode is not configured" }, cors); }

  const reference = "TH-" + order.order_number + "-" + crypto.randomUUID().slice(0, 8);
  const { data: attempt, error: attemptError } = await admin.from("portpos_payment_attempts")
    .insert({ order_id: order.id, provider_reference: reference, amount_minor: order.total_minor, currency: "BDT", status: "creating" })
    .select("id").single();
  if (attemptError || !attempt) return response(503, { error: "Could not create payment attempt" }, cors);

  try {
    const billing = body.billing as Billing;
    const redirect = new URL("/", Deno.env.get("FRONTEND_URL")!);
    redirect.searchParams.set("payment", "return");
    redirect.searchParams.set("order", order.id);
    const ipn = url.replace(/\/+$/, "") + "/functions/v1/portpos-payment?mode=ipn";
    const invoice = await portposRequest(apiBase(mode) + "/invoice", bearerToken(appKey, secretKey), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        order: {
          amount: minorToMajor(order.total_minor), currency: "BDT",
          redirect_url: redirect.toString(), ipn_url: ipn, reference, validity: 1800,
        },
        product: {
          name: "TakiyaHub Order " + order.order_number,
          description: "Digital products and services marketplace order",
        },
        billing: { customer: {
          name: billing.name.trim(), email: billing.email.trim(), phone: billing.phone.trim(),
          address: {
            street: billing.address.street.trim(), city: billing.address.city.trim(),
            state: billing.address.state.trim(), zipcode: billing.address.zipcode.trim(), country: "BD",
          },
        } },
      }),
    });
    const data = invoice.data;
    const checkoutUrl = data?.action?.url;
    const invoiceId = data?.invoice_id;
    if (invoice.result !== "success" || !safeString(invoiceId, 3, 100) ||
        !isAllowedCheckoutUrl(checkoutUrl, mode) || data?.order?.status !== "PENDING") {
      throw new Error("PortPos returned an unexpected invoice response");
    }
    // IPN can arrive before this invoice response is persisted. Never downgrade
    // an attempt that the IPN handler has already marked verified.
    const saved = await admin.from("portpos_payment_attempts").update({
      invoice_id: invoiceId, checkout_url: checkoutUrl, status: "pending", provider_status: "PENDING",
      updated_at: new Date().toISOString(),
    }).eq("id", attempt.id).eq("status", "creating").select("id").maybeSingle();
    if (saved.error) throw new Error("Could not save provider invoice metadata");
    if (!saved.data) {
      const { data: latest, error: latestError } = await admin.from("portpos_payment_attempts")
        .select("status,invoice_id").eq("id", attempt.id).maybeSingle();
      if (latestError || invoiceResponseRaceOutcome(latest?.status, latest?.invoice_id, invoiceId) !== "already_verified") {
        throw new Error("Payment attempt changed before invoice metadata was saved");
      }
    }
    return response(200, { checkout_url: checkoutUrl, invoice_id: invoiceId }, cors);
  } catch {
    // Only fail an attempt still in creation; an IPN may have verified it concurrently.
    await admin.from("portpos_payment_attempts").update({
      status: "needs_review", failure_code: "invoice_creation_uncertain", updated_at: new Date().toISOString(),
    }).eq("id", attempt.id).eq("status", "creating");
    return response(502, { error: "Could not create a PortPos invoice; no payment was confirmed" }, cors);
  }
}

async function handleIpn(req: Request) {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const appKey = Deno.env.get("PORTPOS_APP_KEY");
  const secretKey = Deno.env.get("PORTPOS_SECRET_KEY");
  if (!url || !serviceKey || !appKey || !secretKey) return response(503, { error: "Payment verifier is not configured" });
  let mode: Mode;
  try { mode = modeFromEnv(); }
  catch { return response(503, { error: "Payment verifier mode is not configured" }); }

  const rawBody = await readBoundedBody(req, 16 * 1024);
  if (!rawBody) return response(413, { error: "IPN payload is too large" });
  let payload: Record<string, unknown>;
  try {
    const type = req.headers.get("content-type") || "";
    if (type.includes("application/json")) {
      const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(rawBody));
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("Invalid body");
      payload = parsed as Record<string, unknown>;
    } else if (type.includes("application/x-www-form-urlencoded") || type.includes("multipart/form-data")) {
      const boundedRequest = new Request(req.url, { method: "POST", headers: req.headers, body: new TextDecoder("utf-8", { fatal: true }).decode(rawBody) });
      payload = Object.fromEntries(await boundedRequest.formData());
    } else {
      return response(415, { error: "Unsupported IPN content type" });
    }
  } catch { return response(400, { error: "Invalid IPN payload" }); }

  const invoiceId = payload.invoice;
  const amount = payload.amount;
  const reference = payload.reference;
  if (!safeString(invoiceId, 3, 100) || !safeString(reference, 3, 100)) {
    return response(400, { error: "Missing invoice reference" });
  }
  let amountMinor: number;
  try { amountMinor = majorToMinor(amount); } catch { return response(400, { error: "Invalid amount" }); }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: attempt, error: attemptError } = await admin.from("portpos_payment_attempts")
    .select("id,order_id,provider_reference,invoice_id,amount_minor,currency,status")
    .eq("provider_reference", reference).maybeSingle();
  if (attemptError || !attempt ||
      (attempt.invoice_id !== null && attempt.invoice_id !== invoiceId) ||
      attempt.amount_minor !== amountMinor || attempt.currency !== "BDT") {
    return response(404, { error: "Payment attempt does not match" });
  }
  if (attempt.status === "verified") return response(200, { success: true, duplicate: true });
  if (!isIpnAttemptEligible(attempt.status)) return response(409, { error: "Payment attempt is not eligible for IPN verification" });

  try {
    const verified = await portposRequest(
      apiBase(mode) + "/invoice/ipn/" + encodeURIComponent(invoiceId) + "/" + encodeURIComponent(minorToMajor(amountMinor)),
      bearerToken(appKey, secretKey),
      { method: "GET" },
    );
    const data = verified.data;
    const verifiedAmount = majorToMinor(data?.order?.amount);
    if (verified.result !== "success" || data?.invoice_id !== invoiceId ||
        data?.reference !== reference || data?.order?.status !== "ACCEPTED" ||
        data?.order?.currency !== "BDT" || verifiedAmount !== amountMinor) {
      return response(409, { error: "PortPos server verification did not confirm this payment" });
    }
    const recorded = await admin.rpc("record_verified_order_payment", {
      p_order_id: attempt.order_id, p_provider: "portpos", p_provider_reference: invoiceId,
      p_amount_minor: amountMinor, p_commission_minor: 0, p_currency: "BDT",
    });
    if (recorded.error) return response(503, { error: "Verified payment could not be posted; retry IPN" });
    const updated = await admin.from("portpos_payment_attempts").update({
      invoice_id: invoiceId, status: "verified", provider_status: "ACCEPTED", verified_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    }).eq("id", attempt.id).in("status", ["pending", "creating", "failed", "needs_review"]);
    if (updated.error) return response(503, { error: "Payment posted; attempt finalization must be retried" });
    return response(200, { success: true });
  } catch {
    return response(503, { error: "Payment verification is temporarily unavailable; retry IPN" });
  }
}

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  if (url.searchParams.get("mode") === "ipn") {
    if (req.method !== "POST") return response(405, { error: "Method not allowed" });
    return await handleIpn(req);
  }
  const cors = corsFor(req);
  if (!cors) return response(403, { error: "Request origin is not allowed or FRONTEND_URL is not configured" });
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return response(405, { error: "Method not allowed" }, cors);
  return await handleCreateInvoice(req, cors);
});
