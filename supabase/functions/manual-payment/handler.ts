import { encryptAccountNumber, decryptAccountNumber } from "./crypto.ts";

type Provider = "bkash" | "nagad";
const frontendOrigin = (() => {
  const configured = getEnv("FRONTEND_URL");
  try { return configured ? new URL(configured).origin : ""; }
  catch { return ""; }
})();
const corsHeaders = {
  "Access-Control-Allow-Origin": frontendOrigin,
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
  "Vary": "Origin",
};

function reply(status: number, body: Record<string, unknown>) {
  return Response.json(body, { status, headers: corsHeaders });
}
function isProvider(v: unknown): v is Provider { return v === "bkash" || v === "nagad"; }
function boundedText(v: unknown, min: number, max: number): v is string {
  return typeof v === "string" && v.trim().length >= min && v.trim().length <= max;
}
function uuid(v: unknown): v is string {
  return typeof v === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(v);
}
async function readBody(req: Request): Promise<Record<string, unknown> | null> {
  const declared = Number(req.headers.get("content-length") || "0");
  if (declared > 8192) return null;
  const reader = req.body?.getReader();
  if (!reader) return {};
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const {done,value} = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > 8192) { await reader.cancel(); return null; }
      chunks.push(value);
    }
  } finally { reader.releaseLock(); }
  const bytes = new Uint8Array(total);
  let offset=0;
  for (const chunk of chunks) { bytes.set(chunk,offset); offset+=chunk.byteLength; }
  try {
    const parsed: unknown = JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(bytes));
    return parsed && typeof parsed==="object" && !Array.isArray(parsed) ? parsed as Record<string,unknown> : null;
  } catch { return null; }
}

export function createHandler(clientFactory: (...args: any[]) => any, getEnv: (key: string) => string | undefined) {
  return async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok",{headers:corsHeaders});
  if (req.method !== "POST") return reply(405,{error:"Method not allowed"});

  const frontend = Deno.env.get("FRONTEND_URL")?.replace(/\/+$/,"");
  const origin = req.headers.get("Origin")?.replace(/\/+$/,"");
  if (!frontend || origin !== frontend) return reply(403,{error:"Origin not allowed"});

  const url=Deno.env.get("SUPABASE_URL");
  const anon=Deno.env.get("SUPABASE_ANON_KEY");
  const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const auth=req.headers.get("Authorization");
  if (!url || !anon || !service || !auth?.startsWith("Bearer ")) return reply(503,{error:"Payment service unavailable"});

  const caller=clientFactory(url,anon,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
  const {data:userData,error:userError}=await caller.auth.getUser();
  if (userError || !userData.user) return reply(401,{error:"Valid sign-in required"});
  const admin=clientFactory(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const body=await readBody(req);
  if (!body) return reply(400,{error:"Invalid or oversized request"});
  const action=body.action;

  const {data:profile,error:profileError}=await admin.from("profiles")
    .select("id,role,is_active").eq("id",userData.user.id).maybeSingle();
  if (profileError || !profile || profile.is_active !== true) return reply(403,{error:"Active account required"});

  if (action==="methods") {
    if(profile.role!=="customer") return reply(403,{error:"Active customer account required"});
    const {data:rows,error}=await admin.from("manual_payment_provider_settings")
      .select("provider,account_type,recipient_name,account_number_ciphertext")
      .eq("enabled",true).not("approved_at","is",null).not("approval_reference","is",null);
    if(error) return reply(503,{error:"Payment methods unavailable"});
    const methods=[];
    for(const row of rows||[]) {
      const expected=row.provider==="bkash"?"pra":"merchant";
      if(row.account_type!==expected || !row.account_number_ciphertext || !row.recipient_name) continue;
      try {
        const account_number=await decryptAccountNumber(row.account_number_ciphertext,Deno.env.get("MANUAL_PAYMENT_KEYRING_JSON"));
        methods.push({provider:row.provider,account_type:row.account_type,recipient_name:row.recipient_name,account_number});
      } catch { return reply(503,{error:"Secure payment configuration unavailable"}); }
    }
    return reply(200,{methods});
  }

  if (action==="clear_account") {
    if(profile.role!=="admin") return reply(403,{error:"Admin access required"});
    if(!isProvider(body.provider) || !boundedText(body.reason,3,500))
      return reply(400,{error:"Provider and clear reason are required"});
    const {error}=await admin.rpc("clear_manual_payment_provider_account",{
      p_provider:body.provider,
      p_actor_id:userData.user.id,
      p_reason:(body.reason as string).trim()
    });
    if(error) return reply(409,{error:"Receiving account could not be cleared"});
    return reply(200,{success:true,provider:body.provider,cleared:true,enabled:false});
  }

  if (action==="request_config") {
    if(profile.role!=="admin") return reply(403,{error:"Admin access required"});
    const provider=body.provider;
    const expectedType=provider==="bkash"?"pra":provider==="nagad"?"merchant":null;
    if(!expectedType || body.account_type!==expectedType ||
       !boundedText(body.recipient_name,2,100) ||
       !boundedText(body.account_number,11,11) ||
       !/^01[3-9][0-9]{8}$/.test(body.account_number as string) ||
       !boundedText(body.approval_reference,3,200) ||
       !boundedText(body.evidence_reference,3,500) ||
       body.provider_approved!==true)
      return reply(400,{error:"Valid PRA/Merchant details, written approval reference and evidence reference are required"});
    let encrypted:string;
    try { encrypted=await encryptAccountNumber(body.account_number as string,Deno.env.get("MANUAL_PAYMENT_KEYRING_JSON")); }
    catch { return reply(503,{error:"Secure configuration unavailable; no account data was saved"}); }
    const {data:requestId,error}=await admin.rpc("request_manual_payment_provider_config",{
      p_provider:provider,p_account_type:expectedType,
      p_recipient_name:(body.recipient_name as string).trim(),
      p_account_number_ciphertext:encrypted,
      p_approval_reference:(body.approval_reference as string).trim(),
      p_evidence_reference:(body.evidence_reference as string).trim(),
      p_requester_id:userData.user.id
    });
    if(error || !requestId) return reply(409,{error:"Configuration request was not saved"});
    const {data:request}=await admin.from("manual_payment_provider_config_requests")
      .select("id,provider,account_type,requested_by,configuration_fingerprint,status")
      .eq("id",requestId).maybeSingle();
    if(!request) return reply(503,{error:"Request saved but confirmation could not be loaded"});
    return reply(201,{request});
  }

  if (action==="pending_configs") {
    if(profile.role!=="admin") return reply(403,{error:"Admin access required"});
    const {data:requests,error}=await admin.from("manual_payment_provider_config_requests")
      .select("id,provider,account_type,recipient_name,approval_reference,evidence_reference,configuration_fingerprint,requested_by,requested_at,status")
      .eq("status","pending").order("requested_at",{ascending:true}).limit(20);
    if(error) return reply(503,{error:"Pending provider requests unavailable"});
    return reply(200,{requests:requests||[]});
  }

  if (action==="approve_config") {
    if(profile.role!=="admin") return reply(403,{error:"Admin access required"});
    if(!uuid(body.request_id) || !boundedText(body.configuration_fingerprint,64,64) ||
       !/^[0-9a-f]{64}$/.test(body.configuration_fingerprint as string) ||
       body.confirmed_written_approval!==true)
      return reply(400,{error:"Second Admin confirmation and exact configuration fingerprint are required"});
    const {error}=await admin.rpc("approve_manual_payment_provider_config",{
      p_request_id:body.request_id,p_approver_id:userData.user.id,
      p_confirmed_fingerprint:body.configuration_fingerprint
    });
    if(error) return reply(409,{error:"Approval failed; requester and approver must be different active Admins"});
    return reply(200,{success:true,approved:true,enabled:false,activation_blocked:true});
  }

  if (action==="configure") {
    if(profile.role!=="admin") return reply(403,{error:"Admin access required"});
    if(!isProvider(body.provider) || typeof body.enabled!=="boolean")
      return reply(400,{error:"Invalid provider configuration"});
    const provider=body.provider;
    if(body.enabled===true)
      return reply(409,{error:"Provider activation is blocked pending independent two-person approval"});
    const {error}=await admin.from("manual_payment_provider_settings")
      .update({enabled:false,updated_at:new Date().toISOString()}).eq("provider",provider);
    if(error) return reply(409,{error:"Payment method could not be disabled"});
    return reply(200,{success:true,enabled:false,provider});
  }

  if (action==="submit") {
    if (profile.role !== "customer") return reply(403,{error:"Active customer account required"});
    if (!uuid(body.order_id) || !isProvider(body.provider) ||
        !boundedText(body.transaction_id,4,100) ||
        !/^[A-Za-z0-9-]+$/.test((body.transaction_id as string).trim()) ||
        (body.sender_last4 !== undefined && body.sender_last4 !== null && !/^\d{4}$/.test(String(body.sender_last4))) ||
        !Number.isSafeInteger(body.claimed_amount_minor) || Number(body.claimed_amount_minor)<=0 ||
        !boundedText(body.claimed_at,10,40) || !Number.isFinite(Date.parse(body.claimed_at as string))) {
      return reply(400,{error:"Invalid payment submission fields"});
    }

    const {data:order,error:orderError}=await admin.from("orders")
      .select("id,customer_id,status,currency,total_minor")
      .eq("id",body.order_id).maybeSingle();
    if (orderError || !order || order.customer_id!==userData.user.id) return reply(404,{error:"Order not found"});
    if (order.status!=="pending_payment" || order.currency!=="BDT" ||
        !Number.isSafeInteger(order.total_minor) || order.total_minor<=0) {
      return reply(409,{error:"Order is not awaiting BDT payment"});
    }
    if (Number(body.claimed_amount_minor)!==order.total_minor) return reply(409,{error:"Submitted amount does not match the order total"});

    const {data:setting,error:settingError}=await admin.from("manual_payment_provider_settings")
      .select("provider,enabled,account_type,recipient_name,approval_reference,approved_at")
      .eq("provider",body.provider).maybeSingle();
    if (settingError || !setting || setting.enabled!==true || !setting.approved_at ||
        !setting.approval_reference || !setting.recipient_name) {
      return reply(409,{error:"This payment method is not enabled for business collection"});
    }

    const tx=(body.transaction_id as string).trim().toUpperCase();
    const {data:submissionId,error:submitError}=await admin.rpc("submit_manual_payment_claim",{
      p_order_id:order.id,
      p_customer_id:userData.user.id,
      p_provider:body.provider,
      p_transaction_id:tx,
      p_sender_last4:body.sender_last4 ?? null,
      p_claimed_amount_minor:order.total_minor,
      p_claimed_at:new Date(body.claimed_at as string).toISOString()
    });
    if (submitError || !submissionId) {
      if (submitError?.code==="23505") return reply(409,{error:"This transaction ID was already submitted or this order already has an active submission"});
      return reply(409,{error:"Payment submission was not accepted; verify the transaction details and order status"});
    }
    const {data:submission}=await admin.from("manual_payment_submissions")
      .select("id,status,created_at").eq("id",submissionId).maybeSingle();
    if (!submission) return reply(503,{error:"Submission was saved; its status could not be loaded"});
    return reply(201,{submission});
  }

  if (action==="review_queue") {
    if (profile.role!=="admin") return reply(403,{error:"Admin access required"});
    const {data:rows,error}=await admin.from("manual_payment_submissions")
      .select("id,order_id,customer_id,provider,transaction_id_normalized,sender_last4,claimed_amount_minor,claimed_at,status,created_at")
      .in("status",["submitted","needs_review"]).order("created_at",{ascending:true}).limit(100);
    if(error) return reply(503,{error:"Could not load review queue"});
    return reply(200,{submissions:rows});
  }

  if (action==="review") {
    if (profile.role!=="admin") return reply(403,{error:"Admin access required"});
    if (!uuid(body.submission_id) || !["approve","reject","needs_review"].includes(String(body.decision)) ||
        !boundedText(body.reason,3,1000)) return reply(400,{error:"Invalid review request"});
    const decision=String(body.decision);
    const receiverMatches=body.receiver_matches===true;
    const verifiedAmount=body.verified_amount_minor===undefined ? null : body.verified_amount_minor;
    if (decision==="approve" && (!receiverMatches || !Number.isSafeInteger(verifiedAmount) || Number(verifiedAmount)<=0)) {
      return reply(400,{error:"Approval requires confirmed recipient and exact verified amount"});
    }
    const {data:paymentId,error}=await admin.rpc("finalize_manual_payment_review",{
      p_submission_id:body.submission_id,
      p_decision:decision,
      p_review_reason:(body.reason as string).trim(),
      p_receiver_matches:receiverMatches,
      p_verified_amount_minor:decision==="approve"?Number(verifiedAmount):null,
      p_reviewer_id:userData.user.id
    });
    if(error) return reply(409,{error:"Review was not finalized; recheck the submission and order"});
    return reply(200,{success:true,payment_id:paymentId,decision});
  }
  return reply(400,{error:"Unsupported action"});
};
}
