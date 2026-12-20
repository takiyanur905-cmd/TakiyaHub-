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
    if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED" } }); return; }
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
app.get("/api/v1/customer/orders/:orderId", auth, wrap(async (req, res) => {
  if (!id.safeParse(req.params.orderId).success) {
    res.status(400).json({ error: { code: "INVALID_INPUT" } }); return;
  }
  const { data, error } = await req.db!.from("orders")
    .select("id,order_number,feature_key,status,total_paisa,currency,created_at,updated_at")
    .eq("id", req.params.orderId).eq("customer_id", req.user!.id).maybeSingle();
  if (error) { res.status(503).json({ error: { code: "ORDER_UNAVAILABLE" } }); return; }
  if (!data) { res.status(404).json({ error: { code: "ORDER_NOT_FOUND" } }); return; }
  res.json({ data });
}));
app.get("/api/v1/customer/payments", auth, wrap(async (req, res) => {
  const { data: orders, error: orderError } = await req.db!.from("orders")
    .select("id").eq("customer_id", req.user!.id);
  if (orderError) { res.status(503).json({ error: { code: "ORDERS_UNAVAILABLE" } }); return; }
  const orderIds = (orders ?? []).map((order) => order.id);
  if (orderIds.length === 0) { res.json({ data: [] }); return; }
  const { data, error } = await req.db!.from("payments")
    .select("id,order_id,provider,status,amount_paisa,created_at,reviewed_at")
    .in("order_id", orderIds);
  if (error) { res.status(503).json({ error: { code: "PAYMENTS_UNAVAILABLE" } }); return; }
  res.json({ data: data ?? [] });
}));
app.post("/api/v1/customer/refunds", auth, callRpc("request_refund", z.object({
  p_payment_id: id, p_amount_paisa: money, p_reason: z.string().trim().min(5).max(1000),
  p_idempotency_key: z.string().min(12).max(128)
})));

// Paid advertising and sponsored-promotion checkout.
app.post("/api/v1/customer/payments/:paymentId/submit-evidence", auth, wrap(async(req,res)=>{
  const paymentId=id.safeParse(req.params.paymentId);
  const body=z.object({
    p_provider_reference:z.string().trim().min(4).max(200),
    p_evidence_uri:z.string().url().refine(value=>value.startsWith("https://"),"HTTPS URL required")
  }).safeParse(req.body);
  if(!paymentId.success||!body.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {error}=await req.db!.rpc("submit_campaign_payment_evidence",{
    p_payment_id:paymentId.data,...body.data
  });
  if(error){res.status(409).json({error:{code:"PAYMENT_EVIDENCE_REJECTED"}});return;}
  res.json({data:{success:true,status:"submitted"}});
}));
app.post("/api/v1/customer/campaign-checkout", auth, callRpc("request_campaign_checkout", z.object({
  p_campaign_type: z.enum(["advertising","sponsored_promotion"]),
  p_campaign_id: id,
  p_idempotency_key: z.string().trim().min(12).max(128)
})));
app.get("/api/v1/admin/campaigns", auth, wrap(async(req,res)=>{
  const status=typeof req.query.status==="string"?req.query.status:"pending";
  const limit=Number(req.query.limit??100);
  if(!["all","pending","approved","rejected"].includes(status)||!Number.isInteger(limit)||limit<1||limit>100){
    res.status(400).json({error:{code:"INVALID_INPUT"}});return;
  }
  const {data:roles,error:roleError}=await req.db!.rpc("current_user_roles");
  if(roleError||!(roles??[]).some((role:string)=>["super_admin","content_admin","finance_admin"].includes(role))){
    res.status(403).json({error:{code:"FORBIDDEN"}});return;
  }
  const {data,error}=await req.db!.rpc("admin_list_paid_campaigns",{p_review_status:status,p_limit:limit});
  if(error){res.status(503).json({error:{code:"CAMPAIGN_QUEUE_UNAVAILABLE"}});return;}
  res.json({data:data??[]});
}));
app.post("/api/v1/admin/campaigns/:campaignType/:campaignId/decision", auth, wrap(async (req,res)=>{
  const type=z.enum(["advertising","sponsored_promotion"]).safeParse(req.params.campaignType);
  const campaignId=id.safeParse(req.params.campaignId);
  const body=z.object({p_decision:z.enum(["approved","rejected","paused"]),p_reason:z.string().trim().min(5).max(1000)}).safeParse(req.body);
  if(!type.success||!campaignId.success||!body.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {data:roles,error:roleError}=await req.db!.rpc("current_user_roles");
  if(roleError||!(roles??[]).some((role:string)=>["super_admin","content_admin","finance_admin"].includes(role))){
    res.status(403).json({error:{code:"FORBIDDEN"}});return;
  }
  const {error}=await req.db!.rpc("admin_review_paid_campaign",{
    p_campaign_type:type.data,p_campaign_id:campaignId.data,...body.data
  });
  if(error){res.status(409).json({error:{code:"CAMPAIGN_REVIEW_REJECTED"}});return;}
  res.json({data:{success:true}});
}));

// Affiliate attribution and earnings.
app.post("/api/v1/affiliate/clicks", auth, callRpc("create_affiliate_click", z.object({
  p_program_id: id, p_click_token_hash: z.string().regex(/^[a-f0-9]{64}$/)
})));
app.post("/api/v1/affiliate/attribute-order", auth, callRpc("attribute_affiliate_order", z.object({
  p_order_id: id, p_click_token_hash: z.string().regex(/^[a-f0-9]{64}$/)
})));
app.get("/api/v1/affiliate/statement", auth, wrap(async (req, res) => {
  const { data, error } = await req.db!.rpc("affiliate_commission_statement");
  if (error) { res.status(503).json({ error: { code: "AFFILIATE_STATEMENT_UNAVAILABLE" } }); return; }
  res.json({ data });
}));
app.get("/api/v1/admin/affiliate-programs", auth, wrap(async (req, res) => {
  const { data: roles, error: roleError } = await req.db!.rpc("current_user_roles");
  if (roleError || !(roles ?? []).some((role: string) => ["super_admin","content_admin","seller_admin"].includes(role))) {
    res.status(403).json({ error: { code: "FORBIDDEN" } }); return;
  }
  const status = typeof req.query.status === "string" ? req.query.status : "pending_review";
  const limit = Number(req.query.limit ?? 50);
  const offset = Number(req.query.offset ?? 0);
  if (!["all","pending_review","active","paused","rejected"].includes(status)
    || !Number.isInteger(limit) || limit<1 || limit>100 || !Number.isInteger(offset) || offset<0) {
    res.status(400).json({ error: { code: "INVALID_INPUT" } }); return;
  }
  const { data, error } = await req.db!.rpc("admin_list_affiliate_programs", {
    p_status: status, p_limit: limit, p_offset: offset
  });
  if (error) { res.status(503).json({ error: { code: "AFFILIATE_QUEUE_UNAVAILABLE" } }); return; }
  res.json({ data: data ?? [] });
}));
app.post("/api/v1/admin/affiliate-programs/:id/decision", auth, wrap(async (req, res) => {
  const parsedId = id.safeParse(req.params.id);
  if (!parsedId.success) { res.status(400).json({ error: { code: "INVALID_ID" } }); return; }
  const schema = z.object({ p_decision: z.enum(["approved","rejected","paused"]), p_reason: z.string().trim().min(5).max(1000) });
  const parsed = schema.safeParse(req.body);
  if (!parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { data: roles, error: roleError } = await req.db!.rpc("current_user_roles");
  if (roleError || !(roles ?? []).some((role: string) => ["super_admin","content_admin","seller_admin"].includes(role))) {
    res.status(403).json({ error: { code: "FORBIDDEN" } }); return;
  }
  const { error } = await req.db!.rpc("admin_review_affiliate_program", {
    p_program_id: parsedId.data, ...parsed.data
  });
  if (error) { res.status(409).json({ error: { code: "AFFILIATE_REVIEW_REJECTED" } }); return; }
  res.json({ data: { success: true } });
}));

app.get("/api/v1/admin/affiliate-reconciliation", auth, wrap(async (req, res) => {
  const { data: roles, error: roleError } = await req.db!.rpc("current_user_roles");
  if (roleError || !(roles ?? []).some((role: string) => ["super_admin","finance_admin","analyst"].includes(role))) {
    res.status(403).json({ error: { code: "FORBIDDEN" } }); return;
  }
  const { data, error } = await req.db!.rpc("admin_affiliate_reconciliation");
  if (error) { res.status(503).json({ error: { code: "AFFILIATE_RECONCILIATION_UNAVAILABLE" } }); return; }
  res.json({ data });
}));

// Seller workspace.
app.get("/api/v1/seller/orders", auth, list("orders", "id,order_number,feature_key,status,total_paisa,created_at", "seller_id"));
app.get("/api/v1/seller/commissions", auth, list("commissions", "id,order_id,amount_paisa,rate_bps,status,created_at", "seller_id"));
app.get("/api/v1/seller/statement", auth, wrap(async (req, res) => {
  const { data: roles, error: roleError } = await req.db!.rpc("current_user_roles");
  if (roleError || !(roles ?? []).includes("seller")) {
    res.status(403).json({ error: { code: "SELLER_REQUIRED" } }); return;
  }
  const { data, error } = await req.db!.rpc("seller_commission_statement");
  if (error) { res.status(503).json({ error: { code: "SELLER_STATEMENT_UNAVAILABLE" } }); return; }
  res.json({ data });
}));
app.get("/api/v1/seller/payouts", auth, list("payouts", "id,amount_paisa,method,destination_masked,status,requested_at,paid_at", "seller_id"));
app.post("/api/v1/seller/payouts", auth, callRpc("request_seller_payout", z.object({
  p_amount_paisa: money, p_method: z.string().trim().min(2).max(40),
  p_destination_masked: z.string().trim().min(4).max(120),
  p_idempotency_key: z.string().min(12).max(128)
})));

const requireRoles = (allowed: string[]) => wrap(async (req, res, next) => {
  const { data, error } = await req.db!.rpc("current_user_roles");
  if (error || !(data ?? []).some((role: string) => allowed.includes(role))) {
    res.status(403).json({ error: { code: "FORBIDDEN" } }); return;
  }
  next();
});

// Admin reads are guarded in SQL/RLS too; finance mutations use SECURITY DEFINER RPCs with role checks.
app.get("/api/v1/admin/payments", auth, wrap(async (req, res) => {
  const { data: roles, error: roleError } = await req.db!.rpc("current_user_roles");
  if (roleError || !(roles ?? []).some((r: string) => ["super_admin", "finance_admin"].includes(r))) {
    res.status(403).json({ error: { code: "FORBIDDEN" } }); return;
  }
  const { data, error } = await req.db!.from("payments")
    .select("id,order_id,provider,provider_reference,amount_paisa,status,evidence_uri,created_at")
    .in("status", ["submitted"]).order("created_at").limit(100);
  if (error) { res.status(503).json({ error: { code: "PAYMENT_QUEUE_UNAVAILABLE" } }); return; }
  // Evidence object paths are private; never return raw storage paths in the admin list.
  res.json({ data: (data ?? []).map(({ evidence_uri, ...payment }) => ({
    ...payment, evidence_submitted: Boolean(evidence_uri)
  })) });
}));
app.get("/api/v1/admin/refunds", auth, requireRoles(["super_admin","finance_admin","support_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({status:z.enum(["open","requested","approved","processing","completed","rejected","failed"]).default("open"),limit:z.coerce.number().int().min(1).max(100).default(50),offset:z.coerce.number().int().min(0).default(0)}).safeParse(req.query);
  if(!parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  let query=req.db!.from("refunds").select("id,payment_id,amount_paisa,reason,status,requested_by,approved_by,created_at").order("created_at",{ascending:true}).range(parsed.data.offset,parsed.data.offset+parsed.data.limit-1);
  if(parsed.data.status==="open") query=query.in("status",["requested","approved","processing"]);
  else query=query.eq("status",parsed.data.status);
  const {data,error}=await query;
  if(error){res.status(503).json({error:{code:"REFUND_QUEUE_UNAVAILABLE"}});return;}
  res.json({data:data ?? []});
}));
app.get("/api/v1/admin/payouts", auth, requireRoles(["super_admin","finance_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({status:z.enum(["open","requested","under_review","approved","processing","paid","rejected","failed"]).default("open"),limit:z.coerce.number().int().min(1).max(100).default(50),offset:z.coerce.number().int().min(0).default(0)}).safeParse(req.query);
  if(!parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  let query=req.db!.from("payouts").select("id,seller_id,amount_paisa,method,destination_masked,status,proof_uri,requested_at,reviewed_at,paid_at").order("requested_at",{ascending:true}).range(parsed.data.offset,parsed.data.offset+parsed.data.limit-1);
  if(parsed.data.status==="open") query=query.in("status",["requested","under_review","approved","processing"]);
  else query=query.eq("status",parsed.data.status);
  const {data,error}=await query;
  if(error){res.status(503).json({error:{code:"PAYOUT_QUEUE_UNAVAILABLE"}});return;}
  res.json({data:data ?? []});
}));
app.get("/api/v1/admin/orders", auth, requireRoles(["super_admin","finance_admin","support_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({status:z.enum(["all","pending","awaiting_payment","paid","processing","fulfilled","cancelled","refunded","partially_refunded"]).default("all"),limit:z.coerce.number().int().min(1).max(100).default(50),offset:z.coerce.number().int().min(0).default(0)}).safeParse(req.query);
  if(!parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  let query=req.db!.from("orders").select("id,order_number,feature_key,status,total_paisa,currency,created_at").order("created_at",{ascending:false}).range(parsed.data.offset,parsed.data.offset+parsed.data.limit-1);
  if(parsed.data.status!=="all") query=query.eq("status",parsed.data.status);
  const {data,error}=await query;
  if(error){res.status(503).json({error:{code:"ORDER_QUEUE_UNAVAILABLE"}});return;}
  res.json({data:data ?? []});
}));

app.post("/api/v1/admin/payments/:paymentId/decision", auth, requireRoles(["super_admin","finance_admin"]), wrap(async (req, res) => {
  const parsed = z.object({ p_decision: z.enum(["approved", "rejected"]), p_reason: z.string().trim().min(5).max(1000) }).safeParse(req.body);
  if (!id.safeParse(req.params.paymentId).success || !parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { error } = await req.db!.rpc("admin_review_payment", { p_payment_id: req.params.paymentId, ...parsed.data });
  if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED" } }); return; }
  res.json({ data: { reviewed: true } });
}));
app.post("/api/v1/admin/refunds/:refundId/decision", auth, requireRoles(["super_admin","finance_admin"]), wrap(async (req, res) => {
  const parsed = z.object({ p_decision: z.enum(["approved", "rejected"]), p_reason: z.string().trim().min(5).max(1000) }).safeParse(req.body);
  if (!id.safeParse(req.params.refundId).success || !parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { error } = await req.db!.rpc("admin_review_refund", { p_refund_id: req.params.refundId, ...parsed.data });
  if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED", message: error.message } }); return; }
  res.json({ data: { reviewed: true } });
}));
app.post("/api/v1/admin/payouts/:payoutId/decision", auth, requireRoles(["super_admin","finance_admin"]), wrap(async (req, res) => {
  const parsed = z.object({ p_decision: z.enum(["approved", "rejected", "paid"]), p_reason: z.string().trim().min(5).max(1000), p_proof_uri: z.string().url().optional().nullable() }).safeParse(req.body);
  if (!id.safeParse(req.params.payoutId).success || !parsed.success) { res.status(400).json({ error: { code: "INVALID_INPUT" } }); return; }
  const { error } = await req.db!.rpc("admin_review_payout", { p_payout_id: req.params.payoutId, ...parsed.data });
  if (error) { res.status(409).json({ error: { code: "WORKFLOW_REJECTED", message: error.message } }); return; }
  res.json({ data: { reviewed: true } });
}));


const listingTable = z.enum(["digital_products","service_listings","classified_listings","physical_products","courses","business_directory_entries","job_posts","events","print_products"]);

app.get("/api/v1/customer/digital-deliveries", auth, wrap(async (req, res) => {
  const { data, error } = await req.db!.from("digital_product_deliveries")
    .select("id,order_id,product_id,product_version,download_limit,download_count,expires_at,created_at")
    .eq("customer_id", req.user!.id).order("created_at", { ascending: false }).limit(100);
  if (error) { res.status(400).json({ error: { code: "QUERY_FAILED" } }); return; }
  res.json({ data: data ?? [] });
}));


// Download authorization, expiry and quota finalization are centralized in the
// trusted Edge Function. Do not call the legacy claim RPC or sign a client-side
// Storage URL here: that RPC is intentionally not executable by API users.
app.get("/api/v1/customer/digital-deliveries/:deliveryId/download", auth, wrap(async (req,res)=>{
  if(!id.safeParse(req.params.deliveryId).success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {data,error}=await req.db!.functions.invoke("digital-product-download",{
    body:{delivery_id:req.params.deliveryId}
  });
  if(error || !data || typeof data.signed_url!=="string"){
    res.status(404).json({error:{code:"DELIVERY_UNAVAILABLE_OR_LIMIT_REACHED"}});return;
  }
  res.json({data:{signed_url:data.signed_url,expires_in_seconds:data.expires_in}});
}));

app.get("/api/v1/seller/application", auth, wrap(async (req,res) => {
  const { data, error } = await req.db!.from("seller_profiles")
    .select("business_name,verification_status,verified_at,created_at,updated_at")
    .eq("user_id",req.user!.id).maybeSingle();
  if (error) { res.status(503).json({error:{code:"SELLER_APPLICATION_UNAVAILABLE"}}); return; }
  res.json({data});
}));
app.post("/api/v1/seller/application", auth, wrap(async (req,res) => {
  const parsed = z.object({business_name:z.string().trim().min(2).max(120)}).safeParse(req.body);
  if (!parsed.success) { res.status(400).json({error:{code:"INVALID_INPUT"}}); return; }
  const {data,error} = await req.db!.rpc("submit_seller_application",{p_business_name:parsed.data.business_name});
  if (error) { res.status(409).json({error:{code:"SELLER_APPLICATION_REJECTED"}}); return; }
  res.json({data:{verification_status:data}});
}));

app.get("/api/v1/seller/listings", auth, wrap(async (req, res) => {
  const domains = [
    ["digital_products", "seller_id", "id,title,price_paisa,status,created_at"],
    ["service_listings", "seller_id", "id,title,price_paisa,status,created_at"],
    ["classified_listings", "seller_id", "id,title,price_paisa,status,created_at"],
    ["physical_products", "seller_id", "id,title,price_paisa,status,created_at"],
    ["courses", "instructor_id", "id,title,price_paisa,status,created_at"],
    ["business_directory_entries", "owner_id", "id,business_name,status,created_at"],
    ["job_posts", "employer_id", "id,title,listing_fee_paisa,status,created_at"],
    ["events", "organizer_id", "id,title,status,starts_at,created_at"],
    ["appointment_services", "provider_id", "id,title,price_paisa,status,created_at"],
    ["reseller_offers", "reseller_id", "id,service_type,provider_name,plan_name,retail_price_paisa,status,created_at"],
    ["print_products", "designer_id", "id,title,product_type,retail_price_paisa,status,created_at"],
    ["lead_forms", "owner_id", "id,title,status,created_at"],
    ["newsletters", "publisher_id", "id,title,price_paisa,cadence,status,created_at"]
  ] as const;
  const results = await Promise.all(domains.map(async ([table, ownerColumn, columns]) => ({
    table,
    result: await req.db!.from(table).select(columns).eq(ownerColumn, req.user!.id)
      .order("created_at", { ascending: false }).limit(100)
  })));
  if (results.some(({ result }) => result.error)) {
    res.status(503).json({ error: { code: "SELLER_LISTINGS_UNAVAILABLE" } }); return;
  }
  res.json({ data: Object.fromEntries(results.map(({ table, result }) => [table, result.data ?? []])) });
}));
app.post("/api/v1/seller/digital-deliveries", auth, callRpc("seller_deliver_digital_product", z.object({
  p_order_id: id, p_product_id: id, p_storage_object_path: z.string().trim().min(3).max(500),
  p_idempotency_key: z.string().min(12).max(128)
})));


app.post("/api/v1/admin/refunds/:refundId/complete", auth, requireRoles(["super_admin","finance_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({p_provider_reference:z.string().trim().min(4).max(200),p_proof_uri:z.string().url(),p_reason:z.string().trim().min(5).max(1000)}).safeParse(req.body);
  if(!id.safeParse(req.params.refundId).success || !parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {error}=await req.db!.rpc("admin_complete_refund",{p_refund_id:req.params.refundId,...parsed.data});
  if(error){res.status(409).json({error:{code:"REFUND_COMPLETION_REJECTED"}});return;}
  res.json({data:{completed:true}});
}));
app.get("/api/v1/admin/finance/reconciliation", auth, requireRoles(["super_admin","finance_admin","analyst"]), wrap(async(_req,res)=>{
  const {data,error}=await _req.db!.rpc("admin_finance_reconciliation");
  if(error){res.status(503).json({error:{code:"RECONCILIATION_UNAVAILABLE"}});return;}
  res.json({data});
}));

app.get("/api/v1/admin/users", auth, requireRoles(["super_admin","support_admin","seller_admin"]), wrap(async (req,res) => {
  const schema=z.object({search:z.string().max(100).optional(),limit:z.coerce.number().int().min(1).max(100).default(50),offset:z.coerce.number().int().min(0).default(0)});
  const parsed=schema.safeParse(req.query);
  if(!parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {data,error}=await req.db!.rpc("admin_list_users",{p_search:parsed.data.search ?? null,p_limit:parsed.data.limit,p_offset:parsed.data.offset});
  if(error){res.status(403).json({error:{code:"ADMIN_QUERY_FAILED"}});return;}
  res.json({data:data ?? []});
}));
app.post("/api/v1/admin/users/:userId/roles", auth, requireRoles(["super_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({role:z.enum(["customer","seller","support_admin","seller_admin","content_admin","finance_admin","analyst"]),grant:z.boolean()}).safeParse(req.body);
  if(!id.safeParse(req.params.userId).success || !parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {error}=await req.db!.rpc("admin_set_user_role",{p_user_id:req.params.userId,p_role:parsed.data.role,p_grant:parsed.data.grant});
  if(error){res.status(409).json({error:{code:"ROLE_CHANGE_REJECTED"}});return;}
  res.json({data:{updated:true}});
}));
app.get("/api/v1/admin/sellers", auth, requireRoles(["super_admin","seller_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({
    status:z.enum(["all","pending","approved","rejected","suspended"]).default("pending"),
    limit:z.coerce.number().int().min(1).max(100).default(50),
    offset:z.coerce.number().int().min(0).default(0)
  }).safeParse(req.query);
  if(!parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {data,error}=await req.db!.rpc("admin_list_seller_applications",{
    p_status:parsed.data.status,p_limit:parsed.data.limit,p_offset:parsed.data.offset
  });
  if(error){res.status(503).json({error:{code:"SELLER_REVIEW_QUEUE_UNAVAILABLE"}});return;}
  res.json({data:data ?? []});
}));
app.post("/api/v1/admin/sellers/:sellerId/verification", auth, requireRoles(["super_admin","seller_admin"]), wrap(async(req,res)=>{
  const parsed=z.object({decision:z.enum(["approved","rejected","suspended"]),reason:z.string().trim().min(5).max(1000)}).safeParse(req.body);
  if(!id.safeParse(req.params.sellerId).success || !parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {error}=await req.db!.rpc("admin_review_seller",{p_seller_id:req.params.sellerId,p_decision:parsed.data.decision,p_reason:parsed.data.reason});
  if(error){res.status(409).json({error:{code:"SELLER_REVIEW_REJECTED"}});return;}
  res.json({data:{reviewed:true}});
}));
app.get("/api/v1/admin/moderation/:table", auth, requireRoles(["super_admin","content_admin","seller_admin"]), wrap(async(req,res)=>{
  const table=listingTable.safeParse(req.params.table);
  if(!table.success){res.status(400).json({error:{code:"INVALID_LISTING_TYPE"}});return;}
  const {data,error}=await req.db!.from(table.data).select("*").in("status",["pending_review"]).order("created_at",{ascending:true}).limit(100);
  if(error){res.status(400).json({error:{code:"MODERATION_QUEUE_UNAVAILABLE"}});return;}
  res.json({data:data ?? []});
}));
app.post("/api/v1/admin/moderation/:table/:listingId", auth, requireRoles(["super_admin","content_admin","seller_admin"]), wrap(async(req,res)=>{
  const table=listingTable.safeParse(req.params.table);
  const parsed=z.object({decision:z.enum(["published","rejected","suspended"]),reason:z.string().trim().min(5).max(1000)}).safeParse(req.body);
  if(!table.success || !id.safeParse(req.params.listingId).success || !parsed.success){res.status(400).json({error:{code:"INVALID_INPUT"}});return;}
  const {error}=await req.db!.rpc("admin_moderate_listing",{p_table:table.data,p_listing_id:req.params.listingId,p_decision:parsed.data.decision,p_reason:parsed.data.reason});
  if(error){res.status(409).json({error:{code:"MODERATION_REJECTED"}});return;}
  res.json({data:{moderated:true}});
}));

app.use((_req, res) => res.status(404).json({ error: { code: "NOT_FOUND" } }));
app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
  console.error("Unhandled API error", err instanceof Error ? err.message : "unknown");
  res.status(500).json({ error: { code: "INTERNAL_ERROR" } });
});
app.listen(env.PORT, () => console.log(`TakiyaHub API listening on port ${env.PORT}`));
