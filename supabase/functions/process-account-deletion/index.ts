import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function corsFor(req: Request): Record<string, string> | null {
  const configuredOrigin = Deno.env.get("FRONTEND_URL")?.replace(/\/+$/, "");
  const requestOrigin = req.headers.get("Origin")?.replace(/\/+$/, "");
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
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return Response.json({ error: "Method not allowed" }, { status: 405, headers: cors });

  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !serviceKey) {
    return Response.json({ error: "Deletion worker is not configured" }, { status: 503, headers: cors });
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return Response.json({ error: "Authentication required" }, { status: 401, headers: cors });
  }

  const caller = createClient(url, anon, { global: { headers: { Authorization: authorization } } });
  const { data: callerData, error: callerError } = await caller.auth.getUser();
  if (callerError || !callerData.user) {
    return Response.json({ error: "Invalid session" }, { status: 401, headers: cors });
  }
  const { data: callerProfile, error: profileError } = await caller
    .from("profiles").select("role,is_active").eq("id", callerData.user.id).maybeSingle();
  if (profileError || callerProfile?.role !== "admin" || callerProfile?.is_active !== true) {
    return Response.json({ error: "Active Admin permission required" }, { status: 403, headers: cors });
  }

  let body: { requestId?: string };
  try { body = await req.json(); } catch {
    return Response.json({ error: "Invalid JSON body" }, { status: 400, headers: cors });
  }
  if (!body.requestId || !/^[0-9a-f-]{36}$/i.test(body.requestId)) {
    return Response.json({ error: "A valid requestId is required" }, { status: 400, headers: cors });
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: request, error: requestError } = await admin
    .from("account_lifecycle_requests")
    .select("id,user_id,status,scheduled_for,request_type")
    .eq("id", body.requestId).maybeSingle();
  if (requestError || !request || request.request_type !== "deletion" ||
      !["approved", "processing"].includes(request.status)) {
    return Response.json({ error: "Approved deletion request not found" }, { status: 404, headers: cors });
  }
  if (request.status === "approved" &&
      (!request.scheduled_for || new Date(request.scheduled_for).getTime() > Date.now())) {
    return Response.json({ error: "The 30-day cooling-off period has not elapsed" }, { status: 409, headers: cors });
  }

  const { data: blockers, error: blockerError } = await admin
    .from("account_deletion_blockers").select("blocker_type,blocker_count").eq("user_id", request.user_id);
  if (blockerError) return Response.json({ error: "Could not verify account obligations" }, { status: 503, headers: cors });
  if (blockers?.length) return Response.json({ error: "Unresolved account obligations block deletion", blockers }, { status: 409, headers: cors });

  // Both refund tables are required to prove item-level refund state. A partial
  // schema is not evidence that an account has no open refund obligations.
  const refundItemsSchema = await admin.from("refund_request_items").select("id").limit(0);
  if (refundItemsSchema.error) {
    return Response.json({ error: "Refund item schema is unavailable; deletion remains blocked" }, { status: 503, headers: cors });
  }

  // Recheck open refunds for every customer/seller order associated with the user.
  try {
    const customerOrders = await fetchAll<{id:string}>(admin.from("orders").select("id").eq("customer_id",request.user_id).order("created_at").order("id"));
    const sellerOrders = await fetchAll<{order_id:string}>(admin.from("order_items").select("order_id").eq("seller_id",request.user_id).order("order_id").order("id"));
    const related = [...new Set([...customerOrders.map(x=>x.id),...sellerOrders.map(x=>x.order_id)])];
    for (let i=0;i<related.length;i+=100) {
      const refunds = await admin.from("refund_requests").select("id")
        .in("order_id",related.slice(i,i+100)).in("status",["requested","approved"]).limit(1);
      // Missing refund tables are not proof that no refunds are open. Fail closed
      // until the canonical refund schema is present and can be queried.
      if (refunds.error) return Response.json({ error: "Could not verify refund requests; deletion remains blocked" }, { status: 503, headers: cors });
      if (refunds.data?.length) {
        return Response.json({ error: "Open refund requests block account deletion" }, { status: 409, headers: cors });
      }
    }
  } catch {
    return Response.json({ error: "Could not verify refund-related order history" }, { status: 503, headers: cors });
  }

  // Claim the request atomically before any destructive work. The database lease
  // is the cross-instance mutex; only one Worker can own a request at a time.
  const claimToken = crypto.randomUUID();
  const claimed = await admin.rpc("claim_account_deletion", {
    p_request_id: request.id, p_claim_token: claimToken,
  });
  if (claimed.error || claimed.data !== request.user_id) {
    return Response.json({ error: claimed.error?.message || "Deletion request is already claimed or not eligible" }, { status: 409, headers: cors });
  }

  const initialRenewal = await admin.rpc("renew_account_deletion_claim", {
    p_request_id: request.id, p_claim_token: claimToken,
  });
  if (initialRenewal.error || initialRenewal.data !== true) {
    return Response.json({ error: "Deletion worker lease expired before processing could begin" }, { status: 409, headers: cors });
  }

  let leaseLost = false;
  let heartbeatBusy = false;
  let lastLeaseRenewalAt = Date.now();
  const leaseIsHealthy = () =>
    !leaseLost && Date.now() - lastLeaseRenewalAt < 120_000;
  const heartbeat = setInterval(async () => {
    if (heartbeatBusy || leaseLost) return;
    heartbeatBusy = true;
    try {
      const renewed = await admin.rpc("renew_account_deletion_claim", {
        p_request_id: request.id, p_claim_token: claimToken,
      });
      if (renewed.error || renewed.data !== true) leaseLost = true;
      else lastLeaseRenewalAt = Date.now();
    } catch {
      leaseLost = true;
    } finally {
      heartbeatBusy = false;
    }
  }, 60_000);

  try {
    const prepared = await admin.rpc("prepare_account_deletion", {
      p_request_id: request.id, p_claim_token: claimToken,
    });
    if (prepared.error || prepared.data !== request.user_id) {
      return Response.json({ error: prepared.error?.message || "Account anonymization failed" }, { status: 409, headers: cors });
    }
    if (!leaseIsHealthy()) {
      return Response.json({ error: "Deletion worker lease could not be confirmed; retry is required" }, { status: 409, headers: cors });
    }

    // Enumerate only after the prepare transaction has deactivated the seller and
    // archived listings, closing the upload-vs-enumeration race. Stable unique
    // ordering prevents offset pagination from skipping rows with duplicate values.
    const files = await fetchAll<{bucket_id:string,object_path:string}>(
      admin.from("account_deletion_product_files_to_remove")
        .select("bucket_id,object_path,product_id")
        .eq("seller_id",request.user_id)
        .order("bucket_id")
        .order("object_path")
    ).catch(() => null);
    if (!files) {
      return Response.json({ error: "Could not enumerate private account files" }, { status: 503, headers: cors });
    }

    const removals = new Map<string, string[]>();
    for (const item of files) {
      const list = removals.get(item.bucket_id) || [];
      list.push(item.object_path); removals.set(item.bucket_id, list);
    }
    for (const [bucket, paths] of removals) {
      if (!leaseIsHealthy()) return Response.json({ error: "Deletion worker lease could not be confirmed; retry is required" }, { status: 409, headers: cors });
      if (paths.length) {
        const removed = await admin.storage.from(bucket).remove(paths);
        if (removed.error) return Response.json({ error: "Private file cleanup failed; retry the same request" }, { status: 503, headers: cors });
      }
    }

    if (!leaseIsHealthy()) return Response.json({ error: "Deletion worker lease could not be confirmed; retry is required" }, { status: 409, headers: cors });
    const existing = await admin.auth.admin.getUserById(request.user_id);
    // The Auth lookup is asynchronous; re-check lease ownership before the
    // destructive Auth delete. An empty successful lookup is ambiguous, not proof
    // that the Auth identity is already absent.
    if (!leaseIsHealthy()) return Response.json({ error: "Deletion worker lease could not be confirmed; retry is required" }, { status: 409, headers: cors });
    if (!existing.error && !existing.data?.user) {
      return Response.json({ error: "Could not verify Auth deletion state; retry is required" }, { status: 503, headers: cors });
    }
    const authUserDeletedAt = (existing.data?.user as ({ deleted_at?: string | null } | undefined))?.deleted_at;
    if (existing.data?.user && !authUserDeletedAt) {
      const removed = await admin.auth.admin.deleteUser(request.user_id, true);
      if (removed.error) {
        const message = removed.error.message.toLowerCase();
        const alreadyAbsent = removed.error.status === 404 || message.includes("user not found") || message.includes("already deleted");
        if (!alreadyAbsent) {
          return Response.json({ error: "Account is anonymized; Auth soft deletion must be retried" }, { status: 503, headers: cors });
        }
      }
    } else if (existing.error && existing.error.status !== 404) {
      return Response.json({ error: "Could not verify Auth deletion state; retry is required" }, { status: 503, headers: cors });
    }

    if (!leaseIsHealthy()) return Response.json({ error: "Deletion worker lease could not be confirmed; retry is required" }, { status: 409, headers: cors });
    const completed = await admin.rpc("complete_account_deletion", {
      p_request_id: request.id, p_claim_token: claimToken,
    });
    if (completed.error) {
      return Response.json({ error: "Auth soft deletion completed; lifecycle record finalization must be retried" }, { status: 503, headers: cors });
    }
    return Response.json({ success: true, requestId: request.id, userId: request.user_id }, { headers: cors });
  } finally {
    clearInterval(heartbeat);
  }
});
