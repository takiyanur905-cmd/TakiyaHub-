function assertEquals(actual: unknown, expected: unknown) {
  if (actual !== expected) throw new Error(`Expected ${String(expected)}, received ${String(actual)}`);
}
import { createHandler } from "./handler.ts";

const origin = "https://marketplace.example";
const env = (key: string) => ({
  ALLOWED_ORIGIN: origin,
  SUPABASE_URL: "https://project.example",
  SUPABASE_ANON_KEY: "anon-test",
  SUPABASE_SERVICE_ROLE_KEY: "service-test",
} as Record<string, string>)[key];

function clientFactory() {
  return { auth: { getUser: async () => ({ data: { user: null }, error: new Error("invalid token") }) } };
}

Deno.test("fails closed when origin allowlist is missing or malformed", async () => {
  const missing = createHandler(clientFactory, () => undefined);
  const missingResponse = await missing(new Request("https://edge.example/validate", {
    method: "POST", headers: { Origin: origin, "Content-Type": "application/json" }, body: "{}",
  }));
  assertEquals(missingResponse.status, 503);
  assertEquals(missingResponse.headers.get("Access-Control-Allow-Origin"), null);

  const malformed = createHandler(clientFactory, () => "https://marketplace.example/path");
  const malformedResponse = await malformed(new Request("https://edge.example/validate", {
    method: "POST", headers: { Origin: origin, "Content-Type": "application/json" }, body: "{}",
  }));
  assertEquals(malformedResponse.status, 503);
});

Deno.test("rejects untrusted origins without reflecting them in CORS", async () => {
  const handler = createHandler(clientFactory, env);
  const response = await handler(new Request("https://edge.example/validate", {
    method: "POST", headers: { Origin: "https://attacker.example", "Content-Type": "application/json" }, body: "{}",
  }));
  assertEquals(response.status, 403);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), null);
});

Deno.test("answers preflight only for the configured origin", async () => {
  const handler = createHandler(clientFactory, env);
  const response = await handler(new Request("https://edge.example/validate", {
    method: "OPTIONS", headers: { Origin: origin },
  }));
  assertEquals(response.status, 204);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), origin);
  assertEquals(response.headers.get("Access-Control-Allow-Methods"), "POST, OPTIONS");
});

Deno.test("rejects unsupported methods and content types before authentication", async () => {
  const handler = createHandler(clientFactory, env);
  const method = await handler(new Request("https://edge.example/validate", {
    method: "GET", headers: { Origin: origin },
  }));
  assertEquals(method.status, 405);
  const contentType = await handler(new Request("https://edge.example/validate", {
    method: "POST", headers: { Origin: origin, "Content-Type": "text/plain" }, body: "{}",
  }));
  assertEquals(contentType.status, 415);
});

Deno.test("enforces declared body ceiling and requires an authorization header", async () => {
  const handler = createHandler(clientFactory, env);
  const tooLarge = await handler(new Request("https://edge.example/validate", {
    method: "POST", headers: { Origin: origin, "Content-Type": "application/json", "Content-Length": "1025" }, body: "{}",
  }));
  assertEquals(tooLarge.status, 413);
  const noAuth = await handler(new Request("https://edge.example/validate", {
    method: "POST", headers: { Origin: origin, "Content-Type": "application/json" }, body: "{}",
  }));
  assertEquals(noAuth.status, 401);
});

Deno.test("rejects invalid sessions before querying protected records", async () => {
  const handler = createHandler(clientFactory, env);
  const response = await handler(new Request("https://edge.example/validate", {
    method: "POST",
    headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer invalid" },
    body: JSON.stringify({ product_id: "11111111-1111-4111-8111-111111111111" }),
  }));
  assertEquals(response.status, 401);
});
