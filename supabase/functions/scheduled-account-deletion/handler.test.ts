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
