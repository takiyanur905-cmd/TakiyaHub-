import { createHandler } from "./handler.ts";

const origin = "https://marketplace.example";
const env = (key: string) => ({
  FRONTEND_URL: origin,
  SUPABASE_URL: "https://project.example",
  SUPABASE_ANON_KEY: "anon-test",
  SUPABASE_SERVICE_ROLE_KEY: "service-test",
} as Record<string, string>)[key];

function assertEquals(actual: unknown, expected: unknown) {
  if (actual !== expected) throw new Error(`Expected ${String(expected)}, received ${String(actual)}`);
}

function scenario(options: {
  userId?: string | null;
  profile?: { id: string; role: string; is_active: boolean } | null;
  methods?: unknown[];
  profileError?: boolean;
} = {}) {
  const calls: string[] = [];
  const profile = options.profile === undefined
    ? { id: options.userId ?? "customer-1", role: "customer", is_active: true }
    : options.profile;
  const caller = {
    auth: { getUser: async () => ({
      data: { user: options.userId === null ? null : { id: options.userId ?? "customer-1" } },
      error: options.userId === null ? new Error("invalid session") : null,
    }) },
  };
  const admin = {
    from(table: string) {
      let result: any = table === "profiles"
        ? { data: profile, error: options.profileError ? new Error("profile read failed") : null }
        : { data: options.methods ?? [], error: null };
      const query: any = {
        select: () => query,
        eq: () => query,
        not: () => query,
        maybeSingle: async () => result,
        then: (resolve: (v: any) => unknown, reject?: (e: unknown) => unknown) =>
          Promise.resolve(result).then(resolve, reject),
        update: (value: unknown) => { calls.push("update:" + JSON.stringify(value)); return query; },
      };
      return query;
    },
    rpc: async (name: string) => { calls.push("rpc:" + name); return { data: null, error: null }; },
  };
  const factory = (_url: string, key: string) => key === "service-test" ? admin : caller;
  const handler = createHandler(factory, env);
  const request = (body: unknown, init: { method?: string; headers?: Record<string, string> } = {}) =>
    new Request("https://edge.example/manual-payment", {
      method: init.method ?? "POST",
      headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer valid", ...(init.headers ?? {}) },
      body: init.method === "GET" || init.method === "OPTIONS" ? undefined : JSON.stringify(body),
    });
  return { handler, request, calls };
}

Deno.test("rejects a foreign origin and does not reflect it in CORS", async () => {
  const s = scenario();
  const response = await s.handler(new Request("https://edge.example/manual-payment", {
    method: "POST", headers: { Origin: "https://attacker.example", Authorization: "Bearer valid" }, body: "{}",
  }));
  assertEquals(response.status, 403);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), origin);
});

Deno.test("answers preflight and rejects unsupported methods", async () => {
  const s = scenario();
  const preflight = await s.handler(new Request("https://edge.example/manual-payment", {
    method: "OPTIONS", headers: { Origin: origin },
  }));
  assertEquals(preflight.status, 200);
  assertEquals(preflight.headers.get("Access-Control-Allow-Methods"), "POST, OPTIONS");
  assertEquals((await s.handler(s.request({}, { method: "GET" }))).status, 405);
});

Deno.test("requires configured Supabase keys and a valid bearer session", async () => {
  const missingKeys = createHandler(() => ({}), (key) => key === "FRONTEND_URL" ? origin : undefined);
  const missing = await missingKeys(new Request("https://edge.example/manual-payment", {
    method: "POST", headers: { Origin: origin, Authorization: "Bearer valid" }, body: "{}",
  }));
  assertEquals(missing.status, 503);
  const invalid = scenario({ userId: null });
  assertEquals((await invalid.handler(invalid.request({ action: "methods" }))).status, 401);
});

Deno.test("rejects malformed and oversized JSON bodies", async () => {
  const s = scenario();
  const malformed = await s.handler(new Request("https://edge.example/manual-payment", {
    method: "POST", headers: { Origin: origin, Authorization: "Bearer valid" }, body: "{",
  }));
  assertEquals(malformed.status, 400);
  const oversized = await s.handler(new Request("https://edge.example/manual-payment", {
    method: "POST", headers: { Origin: origin, Authorization: "Bearer valid" },
    body: JSON.stringify({ action: "methods", padding: "x".repeat(9000) }),
  }));
  assertEquals(oversized.status, 400);
});

Deno.test("fails closed for inactive or unreadable profiles", async () => {
  const inactive = scenario({ profile: { id: "customer-1", role: "customer", is_active: false } });
  assertEquals((await inactive.handler(inactive.request({ action: "methods" }))).status, 403);
  const failed = scenario({ profileError: true });
  assertEquals((await failed.handler(failed.request({ action: "methods" }))).status, 403);
});

Deno.test("returns no payment methods when all providers are disabled", async () => {
  const s = scenario({ methods: [] });
  const response = await s.handler(s.request({ action: "methods" }));
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(Array.isArray(body.methods), true);
  assertEquals(body.methods.length, 0);
});

Deno.test("restricts customer and admin actions to their respective roles", async () => {
  const customer = scenario();
  assertEquals((await customer.handler(customer.request({ action: "review_queue" }))).status, 403);
  const admin = scenario({ profile: { id: "admin-1", role: "admin", is_active: true } });
  assertEquals((await admin.handler(admin.request({ action: "methods" }))).status, 403);
});

Deno.test("blocks provider activation even for an authenticated Admin", async () => {
  const s = scenario({ profile: { id: "admin-1", role: "admin", is_active: true } });
  const response = await s.handler(s.request({ action: "configure", provider: "bkash", enabled: true }));
  assertEquals(response.status, 409);
  assertEquals(s.calls.length, 0);
});

Deno.test("rejects unknown actions and malformed requests", async () => {
  const s = scenario();
  assertEquals((await s.handler(s.request({ action: "unknown" }))).status, 400);
  assertEquals((await s.handler(s.request({ action: "methods" }, { headers: { Origin: "https://wrong.example" } }))).status, 403);
});
