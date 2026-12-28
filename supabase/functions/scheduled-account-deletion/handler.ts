import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

type Env = (key: string) => string | undefined;
type ClientFactory = (url: string, key: string, options?: Record<string, unknown>) => any;

function constantTimeEqual(left: string, right: string): boolean {
  const expectedLength = 64;
  const validHex = (value: string) => /^[0-9a-f]{64}$/i.test(value);
  const candidate = validHex(left) ? left : "0".repeat(expectedLength);
  const expected = validHex(right) ? right : "0".repeat(expectedLength);
  const a = new TextEncoder().encode(candidate);
  const b = new TextEncoder().encode(expected);
  let difference = Number(!validHex(left)) | Number(!validHex(right));
  for (let i = 0; i < expectedLength; i++) difference |= a[i] ^ b[i];
  return difference === 0;
}

export function createDeadlineFetch(
  deadline: number,
  fetchImpl: typeof fetch = fetch,
  perRequestLimitMs = 15_000,
): typeof fetch {
  return async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
    const remaining = deadline - Date.now();
    if (remaining <= 0) throw new DOMException("Worker deadline exceeded", "TimeoutError");
    const controller = new AbortController();
    const upstream = init?.signal ?? (input instanceof Request ? input.signal : undefined);
    if (upstream?.aborted) controller.abort(upstream.reason);
    const onAbort = () => {
      controller.abort(upstream?.reason);
      void reader?.cancel(upstream?.reason).catch(() => {});
    };
    upstream?.addEventListener("abort", onAbort, { once: true });

    let reader: ReadableStreamDefaultReader<Uint8Array> | undefined;
    let timedOut = false;
    const timeoutReason = new DOMException("Worker request timed out", "TimeoutError");
    let cleaned = false;
    const cleanup = () => {
      if (cleaned) return;
      cleaned = true;
      clearTimeout(timeout);
      upstream?.removeEventListener("abort", onAbort);
    };
    const timeout = setTimeout(() => {
      timedOut = true;
      controller.abort(timeoutReason);
      void reader?.cancel(timeoutReason).catch(() => {});
    }, Math.max(1, Math.min(perRequestLimitMs, remaining)));

    try {
      const response = await fetchImpl(input, { ...init, signal: controller.signal });
      if (!response.body) {
        cleanup();
        return response;
      }

      reader = response.body.getReader();
      if (timedOut || upstream?.aborted) {
        const reason = timedOut ? timeoutReason : upstream?.reason;
        await reader.cancel(reason).catch(() => {});
      }

      // Keep the timeout active until the caller has consumed the response body.
      // Fetch resolving response headers is not the end of the network request.
      const body = new ReadableStream<Uint8Array>({
        async pull(streamController) {
          try {
            const part = await reader!.read();
            if (timedOut) throw timeoutReason;
            if (upstream?.aborted) throw upstream.reason ?? new DOMException("Request aborted", "AbortError");
            if (part.done) {
              cleanup();
              streamController.close();
            } else {
              streamController.enqueue(part.value);
            }
          } catch (error) {
            cleanup();
            streamController.error(error);
          }
        },
        async cancel(reason) {
          controller.abort(reason);
          await reader?.cancel(reason).catch(() => {});
          cleanup();
        },
      });
      return new Response(body, {
        status: response.status,
        statusText: response.statusText,
        headers: response.headers,
      });
    } catch (error) {
      cleanup();
      throw error;
    }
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

async function processOne(admin: any, requestId: string): Promise<"completed" | "skipped" | "failed"> {
  const claimToken = crypto.randomUUID();
  const claimed = await admin.rpc("claim_account_deletion", {
    p_request_id: requestId,
    p_claim_token: claimToken,
  });
  if (claimed.error) return "failed";
  if (typeof claimed.data !== "string") return "skipped";
  const userId = claimed.data;
  let prepared = false;
  const release = async () => {
    if (!prepared) {
      await admin.rpc("release_account_deletion_claim", {
        p_request_id: requestId,
        p_claim_token: claimToken,
      });
    }
  };
  const fail = async (): Promise<"failed"> => {
    await release();
    return "failed";
  };
  const renew = async (): Promise<boolean> => {
    const result = await admin.rpc("renew_account_deletion_claim", {
      p_request_id: requestId,
      p_claim_token: claimToken,
    });
    return !result.error && result.data === true;
  };

  try {
    const { data: request, error: requestError } = await admin
      .from("account_lifecycle_requests")
      .select("id,user_id,request_type")
      .eq("id", requestId).maybeSingle();
    if (requestError || !request || request.user_id !== userId || request.request_type !== "deletion") return await fail();

    const { data: blockers, error: blockerError } = await admin
      .from("account_deletion_blockers").select("blocker_type,blocker_count").eq("user_id", userId);
    if (blockerError || blockers?.length) return await fail();

    const schema = await admin.from("refund_request_items").select("id").limit(0);
    if (schema.error) return await fail();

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
      if (refunds.error || refunds.data?.length) return await fail();
    }

    const files = await fetchAll<{ bucket_id: string; object_path: string; product_id: string }>(
      admin.rpc("get_account_deletion_product_files", { p_seller_id: userId }).order("product_id"),
    );
    if (!await renew()) return await fail();

    const result = await admin.rpc("prepare_account_deletion", {
      p_request_id: requestId, p_claim_token: claimToken,
    });
    if (result.error || result.data !== userId) return await fail();
    prepared = true;

    const grouped = new Map<string, string[]>();
    for (const file of files) {
      const paths = grouped.get(file.bucket_id) ?? [];
      paths.push(file.object_path);
      grouped.set(file.bucket_id, paths);
    }
    for (const [bucket, paths] of grouped) {
      for (let offset = 0; offset < paths.length; offset += 100) {
        if (!await renew()) return "failed";
        const removed = await admin.storage.from(bucket).remove(paths.slice(offset, offset + 100));
        if (removed.error) return "failed";
      }
    }

    if (!await renew()) return "failed";
    const existing = await admin.auth.admin.getUserById(userId);
    const deletedAt = (existing.data?.user as ({ deleted_at?: string | null } | undefined))?.deleted_at;
    if (existing.data?.user && !deletedAt) {
      const removed = await admin.auth.admin.deleteUser(userId, true);
      if (removed.error) {
        const message = removed.error.message.toLowerCase();
        const alreadyAbsent = removed.error.status === 404 || message.includes("user not found") || message.includes("already deleted");
        if (!alreadyAbsent) return "failed";
      }
    } else if (existing.error && existing.error.status !== 404) {
      return "failed";
    }

    if (!await renew()) return "failed";
    const completed = await admin.rpc("complete_account_deletion", {
      p_request_id: requestId, p_claim_token: claimToken,
    });
    return completed.error ? "failed" : "completed";
  } catch {
    return await fail();
  }
}

async function hasNonEmptyRequestBody(req: Request): Promise<boolean> {
  const contentLength = req.headers.get("Content-Length");
  if (contentLength !== null) {
    if (!/^\\d+$/.test(contentLength)) return true;
    if (Number(contentLength) > 0) return true;
    if (Number(contentLength) === 0) return false;
  }
  if (req.body === null) return false;

  const reader = req.body.getReader();
  const deadline = Date.now() + 1_000;
  let timeout: ReturnType<typeof setTimeout> | undefined;
  try {
    while (true) {
      const remaining = deadline - Date.now();
      if (remaining <= 0) {
        await reader.cancel().catch(() => {});
        return true;
      }
      const result = await Promise.race([
        reader.read(),
        new Promise<{ done: false; value: Uint8Array }>((resolve) => {
          timeout = setTimeout(() => resolve({ done: false, value: new Uint8Array([0]) }), remaining);
        }),
      ]);
      if (timeout !== undefined) clearTimeout(timeout);
      timeout = undefined;
      if (result.done) return false;
      if (result.value.byteLength > 0) {
        await reader.cancel().catch(() => {});
        return true;
      }
    }
  } catch {
    await reader.cancel().catch(() => {});
    return true;
  } finally {
    if (timeout !== undefined) clearTimeout(timeout);
    reader.releaseLock();
  }
}

export function createHandler(
  clientFactory: ClientFactory = createClient as ClientFactory,
  env: Env = (key) => Deno.env.get(key),
) {
  return async (req: Request): Promise<Response> => {
    if (req.headers.has("Origin")) {
      return Response.json({ error: "Browser-origin requests are not accepted" }, { status: 403 });
    }
    if (req.method !== "POST") return Response.json({ error: "Method not allowed" }, { status: 405 });
    const secret = env("ACCOUNT_DELETION_SCHEDULER_SECRET");
    if (!secret || !/^[0-9a-f]{64}$/i.test(secret)) {
      return Response.json({ error: "Scheduled worker is not configured" }, { status: 503 });
    }
    const supplied = req.headers.get("Authorization")?.replace(/^Bearer /i, "") ?? "";
    if (!constantTimeEqual(supplied, secret)) {
      return Response.json({ error: "Unauthorized" }, { status: 401 });
    }
    if (await hasNonEmptyRequestBody(req)) {
      return Response.json({ error: "Request body must be empty" }, { status: 400 });
    }
    if (!env("SUPABASE_URL") || !env("SUPABASE_SERVICE_ROLE_KEY")) {
      return Response.json({ error: "Scheduled worker backend is not configured" }, { status: 503 });
    }

    const deadline = Date.now() + 45_000;
    const admin = clientFactory(env("SUPABASE_URL")!, env("SUPABASE_SERVICE_ROLE_KEY")!, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { fetch: createDeadlineFetch(deadline) },
    });
    const batch = await admin.rpc("list_due_account_deletion_requests", { p_limit: 5 });
    if (batch.error || !Array.isArray(batch.data)) {
      return Response.json({ error: "Could not read due deletion queue" }, { status: 503 });
    }

    let completed = 0;
    let failed = 0;
    let skipped = 0;
    for (const id of batch.data) {
      if (Date.now() >= deadline) {
        failed += 1;
        break;
      }
      if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id)) {
        failed += 1;
        continue;
      }
      let outcome: "completed" | "skipped" | "failed";
      try {
        outcome = await processOne(admin, id);
      } catch {
        // A thrown network/client error for one item must not abort the rest of
        // this bounded batch. Its lease, if acquired, expires for safe retry.
        outcome = "failed";
      }
      if (outcome === "completed") completed += 1;
      else if (outcome === "failed") failed += 1;
      else skipped += 1;
    }
    return Response.json(
      { success: failed === 0, completed, failed, skipped, batchSize: batch.data.length },
      { status: failed > 0 ? 503 : 200 },
    );
  };
}

