import express, { type NextFunction, type Request, type Response } from "express";
import cors from "cors";
import helmet from "helmet";
import { rateLimit } from "express-rate-limit";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";

const env = z.object({
  PORT: z.coerce.number().int().positive().default(8080),
  SUPABASE_URL: z.string().url(),
  SUPABASE_ANON_KEY: z.string().min(20),
  FRONTEND_ORIGIN: z.string().url().default("http://localhost:5173")
}).parse(process.env);
const app = express();
app.disable("x-powered-by");
app.use(helmet());
app.use(cors({ origin: env.FRONTEND_ORIGIN }));
app.use(express.json({ limit: "32kb" }));
app.use(rateLimit({ windowMs: 60_000, limit: 100, standardHeaders: "draft-7", legacyHeaders: false }));

type Authed = Request & { user?: { id: string; email?: string }; db?: SupabaseClient };
const wrap = (fn: (req: Authed, res: Response, next: NextFunction) => Promise<void>) =>
  (req: Request, res: Response, next: NextFunction) => Promise.resolve(fn(req as Authed, res, next)).catch(next);

const auth = wrap(async (req, res, next) => {
  const h = req.header("authorization");
  const token = h?.startsWith("Bearer ") ? h.slice(7) : "";
  if (!token) { res.status(401).json({ error: { code: "UNAUTHENTICATED" } }); return; }
  const db = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${token}` } }
  });
  const { data, error } = await db.auth.getUser(token);
  if (error || !data.user) { res.status(401).json({ error: { code: "INVALID_SESSION" } }); return; }
  req.user = { id: data.user.id, email: data.user.email };
  req.db = db;
  next();
});
const list = (table: string, columns: string, ownerColumn: string) =>
  wrap(async (req, res) => {
    const { data, error } = await req.db!.from(table).select(columns).eq(ownerColumn, req.user!.id).order("created_at", { ascending: false }).limit(100);
    if (error) { res.status(400).json({ error: { code: "QUERY_FAILED", message: "Unable to load records." } }); return; }
    res.json({ data: data ?? [] });
  });
const callRpc = (name: string, schema: z.ZodTypeAny) =>
  wrap(async (req, res) => {
    const parsed = schema.safeParse(req.body);
    if (!parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT", details: parsed.error.flatten() } }); return; }
    const { data, error } = await req.db!.rpc(name, parsed.data as Record<string, unknown>);
    if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED", message: error.message } }); return; }
    res.json({ data });
  });
const id = z.string().uuid();
const money = z.number().int().positive().max(100_000_000_000);

app.get("/health", (_req, res) => res.json({ ok: true, service: "takiyahub-api" }));
app.get("/api/v1/me", auth, wrap(async (req, res) => {
  const { data: roles, error } = await req.db!.rpc("current_user_roles");
  if (error) { res.status(503).json({ error: { code: "ROLE_LOOKUP_UNAVAILABLE" } }); return; }
  res.json({ data: { ...req.user, roles: roles ?? [] } });
}));
app.get("/api/v1/features", wrap(async (_req, res) => {
  const db = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, { auth: { persistSession: false } });
  const { data, error } = await db.from("feature_catalog").select("feature_key,serial_no,name").eq("enabled", true).order("serial_no");
  if (error) { res.status(503).json({ error: { code: "FEATURES_UNAVAILABLE" } }); return; }
  res.json({ data: data ?? [] });
}));

// Customer workspace: every query is scoped to the authenticated customer.
app.get("/api/v1/customer/orders", auth, list("orders", "id,order_number,feature_key,status,total_paisa,currency,created_at", "customer_id"));
app.get("/api/v1/customer/payments", auth, wrap(async (req, res) => {
  const { data, error } = await req.db!.from("payments").select("id,order_id,provider,status,amount_paisa,created_at,reviewed_at").in("order_id",
    (await req.db!.from("orders").select("id").eq("customer_id", req.user!.id)).data?.map(x => x.id) ?? []);
  if (error) { res.status(400).json({ error: { code: "QUERY_FAILED" } }); return; }
  res.json({ data: data ?? [] });
}));
app.post("/api/v1/customer/refunds", auth, callRpc("request_refund", z.object({
  p_payment_id: id, p_amount_paisa: money, p_reason: z.string().trim().min(5).max(1000),
  p_idempotency_key: z.string().min(12).max(128)
})));

// Seller workspace.
app.get("/api/v1/seller/orders", auth, list("orders", "id,order_number,feature_key,status,total_paisa,created_at", "seller_id"));
app.get("/api/v1/seller/commissions", auth, list("commissions", "id,order_id,amount_paisa,rate_bps,status,created_at", "seller_id"));
app.get("/api/v1/seller/payouts", auth, list("payouts", "id,amount_paisa,method,destination_masked,status,requested_at,paid_at", "seller_id"));
app.post("/api/v1/seller/payouts", auth, callRpc("request_seller_payout", z.object({
  p_amount_paisa: money, p_method: z.string().trim().min(2).max(40),
  p_destination_masked: z.string().trim().min(4).max(120),
  p_idempotency_key: z.string().min(12).max(128)
})));

// Admin reads are guarded in SQL/RLS too; finance mutations use SECURITY DEFINER RPCs with role checks.
app.get("/api/v1/admin/payments", auth, wrap(async (req, res) => {
  const { data: roles, error: roleError } = await req.db!.rpc("current_user_roles");
  if (roleError || !(roles ?? []).some((r: string) => ["super_admin", "finance_admin"].includes(r))) {
    res.status(403).json({ error: { code: "FORBIDDEN" } }); return;
  }
  const { data, error } = await req.db!.from("payments").select("id,order_id,provider,provider_reference,amount_paisa,status,evidence_uri,created_at").in("status", ["submitted"]).order("created_at").limit(100);
  if (error) { res.status(400).json({ error: { code: "QUERY_FAILED" } }); return; }
  res.json({ data: data ?? [] });
}));
app.post("/api/v1/admin/payments/:paymentId/decision", auth, wrap(async (req, res) => {
  const parsed = z.object({ p_decision: z.enum(["approved", "rejected"]), p_reason: z.string().trim().min(5).max(1000) }).safeParse(req.body);
  if (!id.safeParse(req.params.paymentId).success || !parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { error } = await req.db!.rpc("admin_review_payment", { p_payment_id: req.params.paymentId, ...parsed.data });
  if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED", message: error.message } }); return; }
  res.json({ data: { reviewed: true } });
}));
app.post("/api/v1/admin/refunds/:refundId/decision", auth, wrap(async (req, res) => {
  const parsed = z.object({ p_decision: z.enum(["approved", "rejected"]), p_reason: z.string().trim().min(5).max(1000) }).safeParse(req.body);
  if (!id.safeParse(req.params.refundId).success || !parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { error } = await req.db!.rpc("admin_review_refund", { p_refund_id: req.params.refundId, ...parsed.data });
  if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED", message: error.message } }); return; }
  res.json({ data: { reviewed: true } });
}));
app.post("/api/v1/admin/payouts/:payoutId/decision", auth, wrap(async (req, res) => {
  const parsed = z.object({ p_decision: z.enum(["approved", "rejected", "paid"]), p_reason: z.string().trim().min(5).max(1000), p_proof_uri: z.string().url().optional().nullable() }).safeParse(req.body);
  if (!id.safeParse(req.params.payoutId).success || !parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { error } = await req.db!.rpc("admin_review_payout", { p_payout_id: req.params.payoutId, ...parsed.data });
  if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED", message: error.message } }); return; }
  res.json({ data: { reviewed: true } });
}));

app.use((_req, res) => res.status(404).json({ error: { code: "NOT_FOUND" } }));
app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
  console.error("Unhandled API error", err instanceof Error ? err.message : "unknown");
  res.status(500).json({ error: { code: "INTERNAL_ERROR" } });
});
app.listen(env.PORT, () => console.log(`TakiyaHub API listening on port ${env.PORT}`));
