import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function corsFor(req: Request): Record<string, string> | null {
  const configuredOrigin = Deno.env.get("FRONTEND_URL")?.replace(/\\/+$/, "");
  const requestOrigin = req.headers.get("Origin")?.replace(/\\/+$/, "");
  if (!configuredOrigin || !requestOrigin || requestOrigin !== configuredOrigin) return null;
  return {
    "Access-Control-Allow-Origin": configuredOrigin,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "600",
    "Vary": "Origin",
  };
}

async function fetchAll<T>(query: any): Promise<T[]> {
  const rows: T[] = [];
  for (let start = 0; ; start += 1000) {
    const { data, error } = await query.range(start, start + 999);
    if (error) throw error;
    rows.push(...(data || []));
    if (!data || data.length < 1000) return rows;
  }
}

Deno.serve(async (req: Request) => {
  const cors = corsFor(req);
  if (!cors) return Response.json({ error: "Request origin is not allowed or FRONTEND_URL is not configured" }, { status: 403 });
  const respond = (status: number, body: Record<string, unknown>) =>
    Response.json(body, { status, headers: cors });

  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return respond(405, { error: "Method not allowed" });

  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !serviceKey) {
    return respond(503, { error: "Deletion worker is not configured" });
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return respond(401, { error: "Authentication required" });
  }

  const caller = createClient(url, anon, { global: { headers: { Authorization: authorization } } });
  const { data: callerData, error: callerError } = await caller.auth.getUser();
  if (callerError || !callerData.user) {
    return respond(401, { error: "Invalid session" });
  }
  const { data: callerProfile, error: profileError } = await caller
    .from("profiles").select("role,is_active").eq("id", callerData.user.id).maybeSingle();
  if (profileError || callerProfile?.role !== "admin" || callerProfile?.is_active !== true) {
    return respond(403, { error: "Active Admin permission required" });
  }

  let body: { requestId?: string };
  try { body = await req.json(); } catch {
    return respond(400, { error: "Invalid JSON body" });
  }
  if (!body.requestId || !/^[0-9a-f-]{36}$/i.test(body.requestId)) {
    return respond(400, { error: "A valid requestId is required" });
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const claimToken = crypto.randomUUID();
  const claimed = await admin.rpc("claim_account_deletion", {
    p_request_id: body.requestId,
    p_claim_token: claimToken,
  });
  if (claimed.error) {
    return respond(503, { error: "Could not claim account deletion work" });
  }
  if (typeof claimed.data !== "string") {
    return respond(409, { error: "This deletion is not due or another worker currently owns it" });
  }
  const userId = claimed.data;
  let prepared = false;

  const releaseBeforePrepare = async () => {
    if (prepared) return;
    await admin.rpc("release_account_deletion_claim", {
      p_request_id: body.requestId,
      p_claim_token: claimToken,
    });
  };
  const failBeforePrepare = async (
    status: number,
    message: string,
    extra: Record<string, unknown> = {},
  ) => {
    await releaseBeforePrepare();
    return respond(status, { error: message, ...extra });
  };
  const renewClaim = async (): Promise<boolean> => {
    const renewed = await admin.rpc("renew_account_deletion_claim", {
      p_request_id: body.requestId,
      p_claim_token: claimToken,
    });
    return !renewed.error && renewed.data === true;
  };

  const { data: request, error: requestError } = await admin
    .from("account_lifecycle_requests")
    .select("id,user_id,request_type,status,scheduled_for")
    .eq("id", body.requestId).maybeSingle();
  if (requestError || !request || request.user_id !== userId || request.request_type !== "deletion") {
    return failBeforePrepare(409, "Claimed deletion request could not be verified");
  }

  const { data: blockers, error: blockerError } = await admin
    .from("account_deletion_blockers").select("blocker_type,blocker_count").eq("user_id", userId);
  if (blockerError) return failBeforePrepare(503, "Could not verify account obligations");
  if (blockers?.length) {
    return failBeforePrepare(409, "Unresolved account obligations block deletion", { blockers });
  }

  const refundItemsSchema = await admin.from("refund_request_items").select("id").limit(0);
  if (refundItemsSchema.error) {
    return failBeforePrepare(503, "Refund item schema is unavailable; deletion remains blocked");
  }

  let files: { bucket_id: string; object_path: string; product_id: string }[];
  try {
    const customerOrders = await fetchAll<{ id: string }>(
      admin.from("orders").select("id").eq("customer_id", userId).order("created_at"),
    );
    const sellerOrders = await fetchAll<{ order_id: string }>(
      admin.from("order_items").select("order_id").eq("seller_id", userId).order("order_id"),
    );
    const related = [...new Set([...customerOrders.map(x => x.id), ...sellerOrders.map(x => x.order_id)])];
    for (let i = 0; i < related.length; i += 100) {
      const refunds = await admin.from("refund_requests").select("id")
        .in("order_id", related.slice(i, i + 100)).in("status", ["requested", "approved"]).limit(1);
      if (refunds.error) {
        return failBeforePrepare(503, "Could not verify refund requests; deletion remains blocked");
      }
      if (refunds.data?.length) {
        return failBeforePrepare(409, "Open refund requests block account deletion");
      }
    }

    files = await fetchAll<{ bucket_id: string; object_path: string; product_id: string }>(
      admin.from("account_deletion_product_files_to_remove")
        .select("bucket_id,object_path,product_id").eq("seller_id", userId).order("product_id"),
    );
  } catch {
    return failBeforePrepare(503, "Could not verify refund history or enumerate private account files");
  }

  if (!await renewClaim()) {
    return respond(409, { error: "Deletion worker claim expired before preparation; retry is required" });
  }
  const preparedResult = await admin.rpc("prepare_account_deletion", {
    p_request_id: request.id,
    p_claim_token: claimToken,
  });
  if (preparedResult.error || preparedResult.data !== userId) {
    return failBeforePrepare(409, preparedResult.error?.message || "Account anonymization failed");
  }
  prepared = true;

  const removals = new Map<string, string[]>();
  for (const item of files) {
    const list = removals.get(item.bucket_id) || [];
    list.push(item.object_path);
    removals.set(item.bucket_id, list);
  }

  for (const [bucket, paths] of removals) {
    for (let start = 0; start < paths.length; start += 100) {
      if (!await renewClaim()) {
        return respond(503, { error: "Deletion worker lease expired during file cleanup; retry after lease expiry" });
      }
      const removed = await admin.storage.from(bucket).remove(paths.slice(start, start + 100));
      if (removed.error) {
        return respond(503, { error: "Private file cleanup failed; retry the same request after the worker lease expires" });
      }
    }
  }

  if (!await renewClaim()) {
    return respond(503, { error: "Deletion worker lease expired before Auth cleanup; retry is required" });
  }
  const existing = await admin.auth.admin.getUserById(userId);
  const authUserDeletedAt = (existing.data?.user as ({ deleted_at?: string | null } | undefined))?.deleted_at;
  if (existing.data?.user && !authUserDeletedAt) {
    const removed = await admin.auth.admin.deleteUser(userId, true);
    if (removed.error) {
      const message = removed.error.message.toLowerCase();
      const alreadyAbsent = removed.error.status === 404 || message.includes("user not found") || message.includes("already deleted");
      if (!alreadyAbsent) {
        return respond(503, { error: "Account is anonymized; Auth soft deletion must be retried after the worker lease expires" });
      }
    }
  } else if (existing.error && existing.error.status !== 404) {
    return respond(503, { error: "Could not verify Auth deletion state; retry is required after the worker lease expires" });
  }

  if (!await renewClaim()) {
    return respond(503, { error: "Auth soft deletion completed; worker lease expired before finalization, retry is required" });
  }
  const completed = await admin.rpc("complete_account_deletion", {
    p_request_id: request.id,
    p_claim_token: claimToken,
  });
  if (completed.error) {
    return respond(503, { error: "Auth soft deletion completed; lifecycle record finalization must be retried after the worker lease expires" });
  }
  return respond(200, { success: true, requestId: request.id, userId });
});
