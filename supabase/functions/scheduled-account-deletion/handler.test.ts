import { createDeadlineFetch, createHandler } from "./handler.ts";


Deno.test("does not start a backend request after the worker deadline", async () => {
  let called = false;
  const boundedFetch = createDeadlineFetch(Date.now() - 1, async () => {
    called = true;
    return new Response("unexpected");
  });
  let rejected = false;
  try { await boundedFetch("https://backend.example"); } catch { rejected = true; }
  if (!rejected || called) throw new Error("Expired worker deadline must reject before starting fetch");
});

Deno.test("aborts an in-flight backend request at its per-request deadline", async () => {
  let observedAbort = false;
  const boundedFetch = createDeadlineFetch(Date.now() + 1_000, (_input, init) =>
    new Promise<Response>((_resolve, reject) => {
      const signal = init?.signal;
      if (!signal) throw new Error("Expected an abort signal");
      signal.addEventListener("abort", () => {
        observedAbort = true;
        reject(signal.reason);
      }, { once: true });
    }),
  5);
  let rejected = false;
  try { await boundedFetch("https://backend.example"); } catch { rejected = true; }
  if (!rejected || !observedAbort) throw new Error("In-flight backend request was not aborted");
});

Deno.test("keeps the request timeout active while the response body is being read", async () => {
  let cancelled = false;
  const boundedFetch = createDeadlineFetch(
    Date.now() + 1_000,
    async () => new Response(new ReadableStream<Uint8Array>({
      cancel() { cancelled = true; },
    })),
    10,
  );
  const response = await boundedFetch("https://backend.example");
  let rejected = false;
  try {
    await response.text();
  } catch {
    rejected = true;
  }
  if (!rejected || !cancelled) {
    throw new Error("A stalled response body must be cancelled and reject at the request deadline");
  }
});

const secret = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const env = (key: string) => ({
  ACCOUNT_DELETION_SCHEDULER_SECRET: secret,
  SUPABASE_URL: "https://project.example",
  SUPABASE_SERVICE_ROLE_KEY: "service-test",
} as Record<string, string>)[key];

function clientFactory() {
  throw new Error("Backend client must not be created for rejected requests");
}

Deno.test("rejects browser-origin requests before checking the secret", async () => {
  const handler = createHandler(clientFactory, env);
  const response = await handler(new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Origin: "https://attacker.example", Authorization: `Bearer ${secret}` },
  }));
  if (response.status !== 403) throw new Error(`Expected 403, got ${response.status}`);
});

Deno.test("rejects GET and other unsupported methods", async () => {
  const handler = createHandler(clientFactory, env);
  const response = await handler(new Request("https://edge.example/scheduled", { method: "GET" }));
  if (response.status !== 405) throw new Error(`Expected 405, got ${response.status}`);
});

Deno.test("rejects missing and incorrect scheduler secrets", async () => {
  const handler = createHandler(clientFactory, env);
  const missing = await handler(new Request("https://edge.example/scheduled", { method: "POST" }));
  const wrong = await handler(new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Authorization: "Bearer wrong-secret" },
  }));
  if (missing.status !== 401 || wrong.status !== 401) {
    throw new Error(`Expected both requests to return 401; got ${missing.status} and ${wrong.status}`);
  }
});

Deno.test("fails closed when the server secret is absent or too short", async () => {
  const absent = createHandler(clientFactory, (key) => key === "ACCOUNT_DELETION_SCHEDULER_SECRET" ? undefined : env(key));
  const short = createHandler(clientFactory, (key) => key === "ACCOUNT_DELETION_SCHEDULER_SECRET" ? "short" : env(key));
  const request = () => new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Authorization: `Bearer ${secret}` },
  });
  const a = await absent(request());
  const b = await short(request());
  if (a.status !== 503 || b.status !== 503) {
    throw new Error(`Expected both requests to return 503; got ${a.status} and ${b.status}`);
  }
});

Deno.test("rejects a body so callers cannot select arbitrary account requests", async () => {
  const handler = createHandler(clientFactory, env);
  const response = await handler(new Request("https://edge.example/scheduled", {
    method: "POST",
    headers: { Authorization: `Bearer ${secret}`, "Content-Length": "2" },
    body: "{}",
  }));
  if (response.status !== 400) throw new Error(`Expected 400, got ${response.status}`);
});

function batchClient(data: unknown, error: unknown = null) {
  return {
    rpc: async (name: string) => {
      if (name !== "list_due_account_deletion_requests") throw new Error(`Unexpected RPC: ${name}`);
      return { data, error };
    },
  };
}

Deno.test("accepts an empty body stream forwarded by an HTTP gateway", async () => {
  const handler = createHandler(() => batchClient([]), env);
  const response = await handler(new Request("https://edge.example/scheduled", {
    method: "POST",
    headers: { Authorization: `Bearer ${secret}` },
    body: "",
  }));
  const body = await response.json();
  if (response.status !== 200 || body.success !== true || body.batchSize !== 0) {
    throw new Error(`Expected an empty forwarded body to succeed, got ${response.status} ${JSON.stringify(body)}`);
  }
});

Deno.test("returns a retryable 503 when queue retrieval fails", async () => {
  const handler = createHandler(() => batchClient(null, new Error("database unavailable")), env);
  const response = await handler(new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Authorization: `Bearer ${secret}` },
  }));
  if (response.status !== 503) throw new Error(`Expected 503, got ${response.status}`);
});

Deno.test("returns success for an empty due queue", async () => {
  const handler = createHandler(() => batchClient([]), env);
  const response = await handler(new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Authorization: `Bearer ${secret}` },
  }));
  const body = await response.json();
  if (response.status !== 200 || body.success !== true || body.batchSize !== 0) {
    throw new Error(`Unexpected empty-queue response: ${response.status} ${JSON.stringify(body)}`);
  }
});

Deno.test("returns retryable 503 for malformed queued request identifiers", async () => {
  const handler = createHandler(() => batchClient(["not-a-uuid"]), env);
  const response = await handler(new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Authorization: `Bearer ${secret}` },
  }));
  const body = await response.json();
  if (response.status !== 503 || body.success !== false || body.failed !== 1) {
    throw new Error(`Expected retryable failed batch, got ${response.status} ${JSON.stringify(body)}`);
  }
});


const deletionRequestId = "11111111-1111-4111-8111-111111111111";
const deletionUserId = "22222222-2222-4222-8222-222222222222";

function queryResult(rows: unknown[], error: unknown = null) {
  const query: any = {
    select: () => query,
    eq: () => query,
    in: () => query,
    order: () => query,
    limit: () => query,
    range: async () => ({ data: rows, error }),
    maybeSingle: async () => ({ data: rows[0] ?? null, error }),
    then: (resolve: (value: unknown) => unknown, reject: (reason: unknown) => unknown) =>
      Promise.resolve({ data: rows, error }).then(resolve, reject),
  };
  return query;
}

function lifecycleClient(options: { storageError?: boolean; throwFirstClaim?: boolean; duplicateQueue?: boolean } = {}) {
  const calls: string[] = [];
  let claimCalls = 0;
  const admin = {
    rpc(name: string) {
      calls.push(`rpc:${name}`);
      if (name === "list_due_account_deletion_requests") {
        return Promise.resolve({ data: options.duplicateQueue ? [deletionRequestId, deletionRequestId] : [deletionRequestId], error: null });
      }
      if (name === "claim_account_deletion") {
        claimCalls += 1;
        if (options.throwFirstClaim && claimCalls === 1) throw new Error("temporary network failure");
        return Promise.resolve({ data: deletionUserId, error: null });
      }
      if (name === "get_account_deletion_product_files") {
        return queryResult([{ bucket_id: "private-products", object_path: "seller/product/file.pdf", product_id: deletionRequestId }]);
      }
      if (name === "renew_account_deletion_claim") return Promise.resolve({ data: true, error: null });
      if (name === "prepare_account_deletion") return Promise.resolve({ data: deletionUserId, error: null });
      if (name === "complete_account_deletion") return Promise.resolve({ data: true, error: null });
      if (name === "release_account_deletion_claim") return Promise.resolve({ data: true, error: null });
      throw new Error(`Unexpected RPC: ${name}`);
    },
    from(table: string) {
      calls.push(`from:${table}`);
      if (table === "account_lifecycle_requests") {
        return queryResult([{ id: deletionRequestId, user_id: deletionUserId, request_type: "deletion" }]);
      }
      if (table === "account_deletion_blockers") return queryResult([]);
      if (table === "refund_request_items") return queryResult([]);
      if (table === "orders" || table === "order_items" || table === "refund_requests") return queryResult([]);
      throw new Error(`Unexpected table: ${table}`);
    },
    storage: {
      from(bucket: string) {
        return {
          remove: async (paths: string[]) => {
            calls.push(`storage.remove:${bucket}:${paths.join(",")}`);
            return options.storageError ? { error: new Error("storage unavailable") } : { error: null };
          },
        };
      },
    },
    auth: {
      admin: {
        getUserById: async () => ({ data: { user: { id: deletionUserId } }, error: null }),
        deleteUser: async () => {
          calls.push("auth.deleteUser");
          return { error: null };
        },
      },
    },
  };
  return { admin, calls };
}

function authorizedRequest() {
  return new Request("https://edge.example/scheduled", {
    method: "POST", headers: { Authorization: `Bearer ${secret}` },
  });
}

Deno.test("completes the full scheduled deletion lifecycle and removes private files", async () => {
  const fixture = lifecycleClient();
  const handler = createHandler(() => fixture.admin, env);
  const response = await handler(authorizedRequest());
  const body = await response.json();
  if (response.status !== 200 || body.success !== true || body.completed !== 1 || body.failed !== 0) {
    throw new Error(`Expected completed lifecycle, got ${response.status} ${JSON.stringify(body)}`);
  }
  for (const expected of [
    "rpc:claim_account_deletion",
    "rpc:prepare_account_deletion",
    "storage.remove:private-products:seller/product/file.pdf",
    "auth.deleteUser",
    "rpc:complete_account_deletion",
  ]) {
    if (!fixture.calls.includes(expected)) throw new Error(`Missing lifecycle operation: ${expected}`);
  }
  if (fixture.calls.includes("rpc:release_account_deletion_claim")) {
    throw new Error("A completed preparation must retain its lease until finalization");
  }
});

Deno.test("continues the bounded batch after an unexpected per-item exception", async () => {
  const fixture = lifecycleClient({ throwFirstClaim: true, duplicateQueue: true });
  const handler = createHandler(() => fixture.admin, env);
  const response = await handler(authorizedRequest());
  const body = await response.json();
  if (response.status !== 503 || body.success !== false || body.failed !== 1 || body.completed !== 1) {
    throw new Error(`Expected one failed item and one completed item, got ${response.status} ${JSON.stringify(body)}`);
  }
  if (fixture.calls.filter(call => call === "rpc:complete_account_deletion").length !== 1) {
    throw new Error("The later item should complete despite the earlier thrown exception");
  }
});

Deno.test("returns retryable failure and retains the lease after prepared file cleanup fails", async () => {
  const fixture = lifecycleClient({ storageError: true });
  const handler = createHandler(() => fixture.admin, env);
  const response = await handler(authorizedRequest());
  const body = await response.json();
  if (response.status !== 503 || body.success !== false || body.failed !== 1) {
    throw new Error(`Expected retryable post-prepare failure, got ${response.status} ${JSON.stringify(body)}`);
  }
  if (!fixture.calls.includes("rpc:prepare_account_deletion")) {
    throw new Error("Expected account preparation before simulated Storage failure");
  }
  if (fixture.calls.includes("rpc:release_account_deletion_claim")) {
    throw new Error("Post-prepare failure must retain the lease for safe expiry and retry");
  }
  if (fixture.calls.includes("rpc:complete_account_deletion")) {
    throw new Error("Failed file cleanup must not finalize account deletion");
  }
});
