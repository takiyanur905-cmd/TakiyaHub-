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


const productId = "11111111-1111-4111-8111-111111111111";
const sellerId = "user-seller-1";

function makeScenario(options: {
  uploadedBy?: string;
  productSeller?: string;
  sellerRole?: string;
  sellerActive?: boolean;
  productStatus?: string;
  deliveryType?: string;
  bucketId?: string;
  objectPath?: string;
  byteSize?: number;
  afterObjectId?: string;
  afterUpdatedAt?: string;
  evidenceError?: boolean;
} = {}) {
  const evidenceCalls: unknown[] = [];
  let objectReadCount = 0;
  let downloadCalls = 0;
  const file = {
    product_id: productId, bucket_id: options.bucketId ?? "takiya-product-files", object_path: options.objectPath ?? `${productId}/file.txt`,
    mime_type: "text/plain", byte_size: options.byteSize ?? 5,
    uploaded_by: options.uploadedBy ?? sellerId,
  };
  const product = {
    seller_id: options.productSeller ?? sellerId,
    delivery_type: options.deliveryType ?? "digital_file", status: options.productStatus ?? "draft",
  };
  const seller = {
    role: options.sellerRole ?? "seller",
    is_active: options.sellerActive ?? true,
  };
  const before = { id: "storage-object-1", metadata: { size: "5" }, updated_at: "2026-12-25T10:00:00Z" };
  const after = {
    id: options.afterObjectId ?? before.id,
    metadata: { size: "5" },
    updated_at: options.afterUpdatedAt ?? before.updated_at,
  };
  const query = (table: string) => {
    let filters: Record<string, unknown> = {};
    const builder = {
      select() { return builder; },
      eq(key: string, value: unknown) { filters[key] = value; return builder; },
      async maybeSingle() {
        if (table === "product_files") return { data: file, error: null };
        if (table === "products") return { data: product, error: null };
        if (table === "profiles") return { data: seller, error: null };
        if (table === "objects") {
          objectReadCount += 1;
          const current = objectReadCount === 1 ? before : after;
          return { data: filters.name === file.object_path && filters.bucket_id === file.bucket_id ? current : null, error: null };
        }
        return { data: null, error: null };
      },
    };
    return builder;
  };
  const admin = {
    from: (table: string) => query(table),
    schema: (_name: string) => ({ from: (table: string) => query(table) }),
    storage: { from: (_bucket: string) => ({ download: async (_path: string) => { downloadCalls += 1; return { data: new Blob(["hello"], { type: "text/plain" }), error: null }; } }) },
    rpc: async (...args: unknown[]) => { evidenceCalls.push(args); return { error: options.evidenceError ? new Error("write failed") : null }; },
  };
  const factory = (_url: string, key: string) => key === "service-test"
    ? admin
    : { auth: { getUser: async () => ({ data: { user: { id: sellerId } }, error: null }) } };
  const handler = createHandler(factory, env);
  const request = () => new Request("https://edge.example/validate", {
    method: "POST",
    headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer valid" },
    body: JSON.stringify({ product_id: productId }),
  });
  return { handler, request, evidenceCalls, get downloadCalls() { return downloadCalls; } };
}

Deno.test("rejects a file record outside the dedicated private bucket before privileged download", async () => {
  const scenario = makeScenario({ bucketId: "another-bucket" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.downloadCalls, 0);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects an object path outside the product folder before privileged download", async () => {
  const scenario = makeScenario({ objectPath: "22222222-2222-4222-8222-222222222222/file.txt" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.downloadCalls, 0);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects traversal-like object paths before privileged download", async () => {
  const scenario = makeScenario({ objectPath: `${productId}/../other/file.txt` });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.downloadCalls, 0);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects a file record uploaded by a different account", async () => {
  const scenario = makeScenario({ uploadedBy: "another-user" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects a product not owned by the authenticated seller", async () => {
  const scenario = makeScenario({ productSeller: "another-user" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects a non-editable product state before inspecting file bytes", async () => {
  const scenario = makeScenario({ productStatus: "published" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects a non-file delivery type before inspecting file bytes", async () => {
  const scenario = makeScenario({ deliveryType: "service" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects an inactive seller before inspecting file bytes", async () => {
  const scenario = makeScenario({ sellerActive: false });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects a stored byte-size mismatch without recording evidence", async () => {
  const scenario = makeScenario({ byteSize: 6 });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 422);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects a Storage object version change during validation", async () => {
  const scenario = makeScenario({ afterUpdatedAt: "2026-12-25T10:00:01Z" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 409);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("does not report success when validation evidence cannot be persisted", async () => {
  const scenario = makeScenario({ evidenceError: true });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 409);
  assertEquals(scenario.evidenceCalls.length, 1);
});

Deno.test("records evidence and returns verified metadata for a valid owned file", async () => {
  const scenario = makeScenario();
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  const body = await response.json();
  assertEquals(body.validated, true);
  assertEquals(body.detected_mime_type, "text/plain");
  assertEquals(body.byte_size, 5);
  assertEquals(typeof body.sha256, "string");
  assertEquals(scenario.evidenceCalls.length, 1);
  const call = scenario.evidenceCalls[0] as [string, Record<string, unknown>];
  assertEquals(call[0], "record_product_file_content_validation");
  assertEquals(call[1].p_product_id, productId);
  assertEquals(call[1].p_object_path, `${productId}/file.txt`);
  assertEquals(call[1].p_detected_mime_type, "text/plain");
  assertEquals(call[1].p_byte_size, 5);
  assertEquals(call[1].p_storage_object_id, "storage-object-1");
  assertEquals(call[1].p_storage_object_updated_at, "2026-12-25T10:00:00Z");
  assertEquals(call[1].p_sha256_hex, body.sha256);
});


Deno.test("rejects an oversized streamed body even when Content-Length is absent", async () => {
  const scenario = makeScenario();
  const response = await scenario.handler(new Request("https://edge.example/validate", {
    method: "POST",
    headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer valid" },
    body: JSON.stringify({ product_id: productId, padding: "x".repeat(1100) }),
  }));
  assertEquals(response.status, 413);
  assertEquals(scenario.evidenceCalls.length, 0);
});

Deno.test("rejects an authenticated account whose profile is not a seller", async () => {
  const scenario = makeScenario({ sellerRole: "buyer" });
  const response = await scenario.handler(scenario.request());
  assertEquals(response.status, 403);
  assertEquals(scenario.evidenceCalls.length, 0);
});


Deno.test("marks preflight and authentication error responses as non-cacheable", async () => {
  const handler = createHandler(clientFactory, env);
  const preflight = await handler(new Request("https://edge.example/validate", {
    method: "OPTIONS", headers: { Origin: origin },
  }));
  assertEquals(preflight.status, 204);
  assertEquals(preflight.headers.get("Cache-Control"), "no-store");

  const unauthorized = await handler(new Request("https://edge.example/validate", {
    method: "POST",
    headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer invalid" },
    body: JSON.stringify({ product_id: productId }),
  }));
  assertEquals(unauthorized.status, 401);
  assertEquals(unauthorized.headers.get("Cache-Control"), "no-store");
});
