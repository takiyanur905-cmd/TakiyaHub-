import { afterAll, beforeAll, describe, expect, it } from "vitest";

const base = process.env.API_BASE_URL ?? "http://127.0.0.1:8080";
const token = process.env.TEST_USER_ACCESS_TOKEN;
const adminToken = process.env.TEST_FINANCE_ADMIN_ACCESS_TOKEN;

async function request(path: string, init: RequestInit = {}, bearer?: string) {
  return fetch(`${base}${path}`, {
    ...init,
    headers: { ...(init.headers ?? {}), ...(bearer ? { authorization: `Bearer ${bearer}` } : {}) }
  });
}

describe("TakiyaHub API security and workflow smoke tests", () => {
  it("health endpoint is available", async () => {
    const r = await request("/health");
    expect(r.status).toBe(200);
    expect(await r.json()).toMatchObject({ ok: true });
  });

  it("rejects missing bearer token for profile", async () => {
    expect((await request("/api/v1/me")).status).toBe(401);
  });

  it("does not allow anonymous users to access finance queue", async () => {
    expect((await request("/api/v1/admin/payments")).status).toBe(401);
  });

  it("rejects malformed seller payout requests before database execution", async () => {
    if (!token) return;
    const r = await request("/api/v1/seller/payouts", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ p_amount_paisa: -100, p_method: "", p_destination_masked: "x", p_idempotency_key: "short" })
    }, token);
    expect(r.status).toBe(400);
  });

  it("does not let a normal user call finance approval successfully", async () => {
    if (!token) return;
    const r = await request("/api/v1/admin/payments/not-a-uuid/decision", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ p_decision: "approved", p_reason: "test approval reason" })
    }, token);
    expect([400, 403]).toContain(r.status);
  });

  it("finance admin token can reach protected queue (database role required)", async () => {
    if (!adminToken) return;
    const r = await request("/api/v1/admin/payments", {}, adminToken);
    expect([200, 400]).toContain(r.status);
  });
});
