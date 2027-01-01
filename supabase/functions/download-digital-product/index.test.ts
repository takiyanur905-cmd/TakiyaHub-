import { createHandler } from "./handler.ts";

function assertEquals(actual: unknown, expected: unknown) {
  if (actual !== expected) throw new Error(`Expected ${String(expected)}, received ${String(actual)}`);
}
const origin = "https://takiyanur905-cmd.github.io";
const productId = "11111111-1111-4111-8111-111111111111";
const env = (key: string, transferFlag: string | null | undefined = "true") => {
  const values: Record<string, string | undefined> = {
    SUPABASE_URL: "https://project.example",
    SUPABASE_ANON_KEY: "anon-test",
    SUPABASE_SERVICE_ROLE_KEY: "service-test",
    DIGITAL_FILE_TRANSFER_ENABLED: transferFlag === null ? undefined : transferFlag,
  };
  return values[key];
};

function scenario(options: { userId?: string; authInvalid?: boolean; orderStatus?: string; entitled?: boolean; objectExists?: boolean; itemOwner?: string; grantFails?: boolean; duplicateEntitlement?: boolean; mimeType?: string; byteSize?: number; objectPath?: string; originalName?: string; scanMissing?: boolean; scanStatus?: string; scanObjectId?: string; scanUpdatedAt?: string; scanByteSize?: number; scanEngine?: string; scanVersion?: string; signatureVersion?: string; scanHash?: string; scannedAt?: string; transferFlag?: string | null } = {}) {
  const calls: string[] = [];
  const events: string[] = [];
  let signedUrlCalls = 0;
  let signedUrlTtl = 0;
  let grantCalls = 0;
  const file = { bucket_id: "takiya-product-files", object_path: options.objectPath ?? productId + "/manual.pdf", original_name: options.originalName ?? "manual.pdf", mime_type: options.mimeType ?? "application/pdf", byte_size: options.byteSize ?? 2048 };
  const item = { id: "order-item-1", order_id: "order-1" };
  const object = { id: "storage-object-1", updated_at: "2026-12-26T10:00:00Z", metadata: { size: "2048" } };
  const admin = {
    schema: () => ({ from: () => {
      const query: any = { select: () => query, eq: () => query,
        maybeSingle: async () => ({ data: options.objectExists === false ? null : object, error: null }) };
      return query;
    } }),
    from: (table: string) => {
      const query: any = { select: () => query, eq: () => query,
        limit: async () => ({ data: table === "order_items" ? [item] : [], error: null }),
        maybeSingle: async () => table === "product_file_malware_scans"
          ? ({ data: options.scanMissing ? null : {
              scan_status: options.scanStatus ?? "clean",
              sha256_hex: options.scanHash ?? "a".repeat(64),
              byte_size: options.scanByteSize ?? 2048,
              storage_object_id: options.scanObjectId ?? object.id,
              storage_object_updated_at: options.scanUpdatedAt ?? object.updated_at,
              scanner_engine: options.scanEngine ?? "ClamAV",
              scanner_version: options.scanVersion ?? "1.4.0",
              signature_db_version: options.signatureVersion ?? "28000/2026-12-31T10:00:00.000Z",
              scanned_at: options.scannedAt ?? new Date(Date.now() - 60_000).toISOString(),
            }, error: null })
          : ({ data: { id: item.order_id, customer_id: options.itemOwner ?? options.userId ?? "buyer-1", status: options.orderStatus ?? "paid" }, error: null }) };
      return query;
    },
    storage: { from: () => ({ createSignedUrl: async (_path: string, ttl: number) => { events.push("signed_url_created"); signedUrlCalls++; signedUrlTtl = ttl; return { data: { signedUrl: "https://storage.example/signed" }, error: null }; } }) },
    rpc: async (name: string) => { events.push("access_grant_rpc"); calls.push(name); grantCalls++; return { data: options.grantFails ? null : "grant-1", error: options.grantFails ? new Error("blocked") : null }; },
  };
  const caller = {
    auth: { getUser: async () => options.authInvalid
      ? ({ data: { user: null }, error: new Error("invalid session") })
      : ({ data: { user: { id: options.userId ?? "buyer-1" } }, error: null }) },
    rpc: async () => ({ data: options.entitled === false ? [] : options.duplicateEntitlement ? [file, file] : [file], error: null }),
  };
  const factory = (_url: string, key: string) => key === "service-test" ? admin : caller;
  const handler = createHandler(factory, (key) => env(key, options.transferFlag));
  const request = (body: unknown = { product_id: productId }) => new Request("https://edge.example/download", {
    method: "POST", headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer valid" },
    body: JSON.stringify(body),
  });
  return { handler, request, calls, events, get signedUrlCalls() { return signedUrlCalls; }, get signedUrlTtl() { return signedUrlTtl; }, get grantCalls() { return grantCalls; } };
}

Deno.test("uses the canonical GitHub Pages origin without requiring a runtime origin secret", async () => {
  const handler = createHandler(() => ({}), () => undefined);
  const response = await handler(new Request("https://edge.example/download", { method: "OPTIONS", headers: { Origin: origin } }));
  assertEquals(response.status, 204);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), origin);
});

Deno.test("rejects foreign origins and never reflects them", async () => {
  const s = scenario();
  const response = await s.handler(new Request("https://edge.example/download", { method: "POST", headers: { Origin: "https://evil.example" } }));
  assertEquals(response.status, 403);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), null);
});

Deno.test("rejects unsupported method and content type", async () => {
  const s = scenario();
  assertEquals((await s.handler(new Request("https://edge.example/download", { method: "GET", headers: { Origin: origin } }))).status, 405);
  assertEquals((await s.handler(new Request("https://edge.example/download", { method: "POST", headers: { Origin: origin, "Content-Type": "text/plain" }, body: "{}" }))).status, 415);
});

Deno.test("requires a bearer session and rejects malformed product IDs", async () => {
  const s = scenario();
  assertEquals((await s.handler(new Request("https://edge.example/download", { method: "POST", headers: { Origin: origin, "Content-Type": "application/json" }, body: "{}" }))).status, 401);
  assertEquals((await s.handler(s.request({ product_id: "not-a-uuid" }))).status, 400);
});


Deno.test("rejects an invalid or expired customer session before entitlement lookup", async () => {
  const s = scenario({ authInvalid: true });
  const response = await s.handler(s.request());
  assertEquals(response.status, 401);
  assertEquals(s.grantCalls, 0);
  assertEquals(s.signedUrlCalls, 0);
});

Deno.test("keeps transfers disabled when the feature flag is missing or not exactly true", async () => {
  for (const transferFlag of [null, "false", "TRUE", "1"]) {
    const s = scenario({ transferFlag });
    const response = await s.handler(s.request());
    assertEquals(response.status, 423);
    assertEquals(s.grantCalls, 0);
    assertEquals(s.signedUrlCalls, 0);
  }
});

Deno.test("does not return a URL for unpaid, cancelled, or otherwise ineligible order states", async () => {
  for (const orderStatus of ["pending", "cancelled", "refunded", "failed"]) {
    const s = scenario({ orderStatus });
    const response = await s.handler(s.request());
    assertEquals(response.status, 403);
    assertEquals(s.grantCalls, 0);
    assertEquals(s.signedUrlCalls, 0);
  }
});

Deno.test("does not create a URL without a customer entitlement", async () => {
  const s = scenario({ entitled: false });
  assertEquals((await s.handler(s.request())).status, 404);
  assertEquals(s.signedUrlCalls, 0);
  assertEquals(s.grantCalls, 0);
});

Deno.test("rejects missing private Storage objects before signing", async () => {
  const s = scenario({ objectExists: false });
  assertEquals((await s.handler(s.request())).status, 404);
  assertEquals(s.signedUrlCalls, 0);
});

Deno.test("does not return a URL when the order item belongs to another customer", async () => {
  const s = scenario({ itemOwner: "another-buyer" });
  assertEquals((await s.handler(s.request())).status, 403);
  assertEquals(s.signedUrlCalls, 0);
  assertEquals(s.grantCalls, 0);
});

Deno.test("does not return a URL if the trusted access grant cannot be recorded", async () => {
  const s = scenario({ grantFails: true });
  const response = await s.handler(s.request());
  assertEquals(response.status, 403);
  assertEquals(s.grantCalls, 1);
  assertEquals(s.signedUrlCalls, 0);
  assertEquals(s.events.join(","), "access_grant_rpc");
});

Deno.test("fails closed when malware scan evidence is missing, infected, or errored", async () => {
  for (const options of [
    { scanMissing: true },
    { scanStatus: "infected" },
    { scanStatus: "error" },
  ]) {
    const s = scenario(options);
    const response = await s.handler(s.request());
    assertEquals(response.status, 423);
    assertEquals(s.grantCalls, 0);
    assertEquals(s.signedUrlCalls, 0);
  }
});

Deno.test("rejects stale or incomplete malware scan evidence before access grant", async () => {
  for (const options of [
    { scanObjectId: "stale-object-id" },
    { scanUpdatedAt: "2026-12-27T10:00:00Z" },
    { scanByteSize: 2047 },
    { scanEngine: "" },
    { scanVersion: "" },
    { signatureVersion: "" },
    { scanHash: "invalid" },
    { scannedAt: new Date(Date.now() - 25 * 60 * 60 * 1000).toISOString() },
    { scannedAt: new Date(Date.now() + 10 * 60 * 1000).toISOString() },
  ]) {
    const s = scenario(options);
    const response = await s.handler(s.request());
    assertEquals(response.status, 423);
    assertEquals(s.grantCalls, 0);
    assertEquals(s.signedUrlCalls, 0);
  }
});

Deno.test("records a trusted access grant before returning a short-lived URL", async () => {
  const s = scenario();
  const response = await s.handler(s.request());
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body.access_grant_recorded, true);
  assertEquals(body.expires_in_seconds, 60);
  assertEquals(body.download_url, "https://storage.example/signed");
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  assertEquals(response.headers.get("Vary"), "Origin");
  assertEquals(s.grantCalls, 1);
  assertEquals(s.signedUrlCalls, 1);
  assertEquals(s.signedUrlTtl, 60);
  assertEquals(s.events.join(","), "access_grant_rpc,signed_url_created");
});

Deno.test("rejects oversized streamed request bodies", async () => {
  const s = scenario();
  const response = await s.handler(new Request("https://edge.example/download", {
    method: "POST", headers: { Origin: origin, "Content-Type": "application/json", Authorization: "Bearer valid" },
    body: JSON.stringify({ product_id: productId, padding: "x".repeat(1100) }),
  }));
  assertEquals(response.status, 413);
});

Deno.test("accepts repeat purchases when every entitlement resolves to the same immutable file", async () => {
  const s = scenario({ duplicateEntitlement: true });
  const response = await s.handler(s.request());
  assertEquals(response.status, 200);
  assertEquals(s.grantCalls, 1);
});


Deno.test("rejects tampered product paths and unsafe download filenames before signing", async () => {
  for (const objectPath of [
    "another-product/manual.pdf",
    productId + "/../private.pdf",
    productId + "/nested/manual.pdf",
  ]) {
    const s = scenario({ objectPath });
    assertEquals((await s.handler(s.request())).status, 409);
    assertEquals(s.signedUrlCalls, 0);
  }
  const unsafeName = scenario({ originalName: "../private.pdf" });
  assertEquals((await unsafeName.handler(unsafeName.request())).status, 409);
  assertEquals(unsafeName.signedUrlCalls, 0);
});

Deno.test("rejects unsupported MIME types and oversized file metadata", async () => {
  const unsupported = scenario({ mimeType: "application/zip" });
  assertEquals((await unsupported.handler(unsupported.request())).status, 409);
  assertEquals(unsupported.signedUrlCalls, 0);
  const oversized = scenario({ byteSize: 50 * 1024 * 1024 + 1 });
  assertEquals((await oversized.handler(oversized.request())).status, 409);
  assertEquals(oversized.signedUrlCalls, 0);
});

Deno.test("rejects malformed, future-dated, and stale ClamAV signature database attestations", async () => {
  const stale = scenario({ signatureVersion: "28000/2026-12-20T10:00:00.000Z" });
  const future = scenario({ signatureVersion: "28000/2027-01-02T10:00:00.000Z" });
  const malformed = scenario({ signatureVersion: "daily-20261231" });
  const impossibleCalendarDate = scenario({ signatureVersion: "28000/2026-02-31T10:00:00.000Z" });
  for (const s of [stale, future, malformed, impossibleCalendarDate]) {
    const response = await s.handler(s.request());
    assertEquals(response.status, 423);
    assertEquals(s.grantCalls, 0);
    assertEquals(s.signedUrlCalls, 0);
  }
});
