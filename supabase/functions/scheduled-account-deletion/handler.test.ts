import { createHandler } from "./handler.ts";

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
