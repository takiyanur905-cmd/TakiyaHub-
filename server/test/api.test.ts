import { describe, expect, it } from "vitest";

const base = process.env.API_BASE_URL ?? "http://127.0.0.1:8080";
const userToken = process.env.TEST_USER_ACCESS_TOKEN;
const otherUserToken = process.env.TEST_OTHER_USER_ACCESS_TOKEN;
const financeToken = process.env.TEST_FINANCE_ADMIN_ACCESS_TOKEN;

async function call(path: string, token?: string, init: RequestInit = {}) {
  return fetch(`${base}${path}`, {
    ...init,
    headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}), ...(init.headers ?? {}) }
  });
}

describe("TakiyaHub release-gate API checks", () => {
  it("health is public", async () => {
    const r = await call("/health");
    expect(r.status).toBe(200);
  });

  it("profile requires authentication", async () => {
    expect((await call("/api/v1/me")).status).toBe(401);
  });

  it("finance queue requires authentication", async () => {
    expect((await call("/api/v1/admin/payments")).status).toBe(401);
  });

  it.skipIf(!userToken)("malformed payout request is rejected", async () => {
    const r = await call("/api/v1/seller/payouts", userToken, {
      method: "POST",
      body: JSON.stringify({ p_amount_paisa: 0, p_method: "", p_destination_masked: "x", p_idempotency_key: "short" })
    });
    expect(r.status).toBe(400);
  });

  it.skipIf(!userToken)("invalid payment decision identifier is rejected before RPC", async () => {
    const r = await call("/api/v1/admin/payments/not-a-uuid/decision", userToken, {
      method: "POST", body: JSON.stringify({ p_decision: "approved", p_reason: "valid reason" })
    });
    expect(r.status).toBe(400);
  });

  it.skipIf(!userToken || !otherUserToken)("cross-account customer order access remains scoped", async () => {
    const [a,b] = await Promise.all([
      call("/api/v1/customer/orders", userToken),
      call("/api/v1/customer/orders", otherUserToken)
    ]);
    expect(a.status).toBe(200);
    expect(b.status).toBe(200);
    const aa = await a.json(); const bb = await b.json();
    const idsA = new Set((aa.data ?? []).map((x: {id:string})=>x.id));
    expect((bb.data ?? []).some((x: {id:string})=>idsA.has(x.id))).toBe(false);
  });

  it.skipIf(!userToken || !otherUserToken)("cross-account customer order detail returns not found", async () => {
    const ownOrders = await call("/api/v1/customer/orders", userToken);
    expect(ownOrders.status).toBe(200);
    const payload = await ownOrders.json();
    const orderId = (payload.data ?? [])[0]?.id as string | undefined;
    if (!orderId) return;
    const response = await call(`/api/v1/customer/orders/${orderId}`, otherUserToken);
    expect(response.status).toBe(404);
  });

  it("admin moderation mutation is protected", async () => {
    const response = await call("/api/v1/admin/moderation/digital_products/00000000-0000-0000-0000-000000000000", undefined, {
      method: "POST", body: JSON.stringify({ decision: "published", reason: "valid moderation reason" })
    });
    expect(response.status).toBe(401);
  });

  it.skipIf(!userToken)("invalid moderation table is rejected for authenticated users", async () => {
    const response = await call("/api/v1/admin/moderation/not_a_table", userToken);
    expect([400,403]).toContain(response.status);
  });

  it("seller listing submission requires authentication", async () => {
    const response = await call("/api/v1/seller/digital-deliveries", undefined, {
      method: "POST", body: JSON.stringify({})
    });
    expect(response.status).toBe(401);
  });

  it("admin user management is protected", async () => {
    expect((await call("/api/v1/admin/users")).status).toBe(401);
  });

  it("seller delivery is protected", async () => {
    expect((await call("/api/v1/seller/digital-deliveries", undefined, { method: "POST", body: JSON.stringify({}) })).status).toBe(401);
  });

  it("moderation queue is protected", async () => {
    expect((await call("/api/v1/admin/moderation/digital_products")).status).toBe(401);
  });

  it("customer order detail is protected", async () => {
    expect((await call("/api/v1/customer/orders/00000000-0000-0000-0000-000000000000")).status).toBe(401);
  });

  it("seller listings workspace is protected", async () => {
    expect((await call("/api/v1/seller/listings")).status).toBe(401);
  });

  it("manual Send Money submission requires authentication", async () => {
    expect((await call("/api/v1/customer/payments/00000000-0000-0000-0000-000000000000/submit-evidence",undefined,{
      method:"POST",body:JSON.stringify({p_payment_method:"bkash",p_transaction_id:"TXN-1234"})
    })).status).toBe(401);
  });

  it.skipIf(!userToken)("manual Send Money rejects unsupported payment methods", async () => {
    expect((await call("/api/v1/customer/payments/00000000-0000-0000-0000-000000000000/submit-evidence",userToken,{
      method:"POST",body:JSON.stringify({p_payment_method:"cash",p_transaction_id:"TXN-1234"})
    })).status).toBe(400);
  });

  it.skipIf(!userToken)("manual Send Money rejects short Transaction IDs", async () => {
    expect((await call("/api/v1/customer/payments/00000000-0000-0000-0000-000000000000/submit-evidence",userToken,{
      method:"POST",body:JSON.stringify({p_payment_method:"bkash",p_transaction_id:"TX1"})
    })).status).toBe(400);
  });

  it.skipIf(!userToken)("manual Send Money rejects malformed payment identifiers", async () => {
    expect((await call("/api/v1/customer/payments/not-a-uuid/submit-evidence",userToken,{
      method:"POST",body:JSON.stringify({p_payment_method:"nagad",p_transaction_id:"TXN-1234"})
    })).status).toBe(400);
  });

  it("admin paid campaign queue requires authentication", async () => {
    expect((await call("/api/v1/admin/campaigns")).status).toBe(401);
  });

  it("campaign checkout requires authentication", async () => {
    expect((await call("/api/v1/customer/campaign-checkout", undefined, {
      method:"POST",body:JSON.stringify({
        p_campaign_type:"advertising",
        p_campaign_id:"00000000-0000-0000-0000-000000000000",
        p_idempotency_key:"campaign-checkout-test-001"
      })
    })).status).toBe(401);
  });

  it("admin campaign decision requires authentication", async () => {
    expect((await call("/api/v1/admin/campaigns/advertising/00000000-0000-0000-0000-000000000000/decision", undefined, {
      method:"POST",body:JSON.stringify({p_decision:"approved",p_reason:"review campaign request"})
    })).status).toBe(401);
  });

  it.skipIf(!userToken)("admin campaign decision rejects malformed identifiers", async () => {
    expect((await call("/api/v1/admin/campaigns/advertising/not-a-uuid/decision",userToken,{
      method:"POST",body:JSON.stringify({p_decision:"approved",p_reason:"review campaign request"})
    })).status).toBe(400);
  });

  it("affiliate click creation requires authentication", async () => {
    expect((await call("/api/v1/affiliate/clicks", undefined, {
      method: "POST", body: JSON.stringify({ p_program_id: "00000000-0000-0000-0000-000000000000", p_click_token_hash: "a".repeat(64) })
    })).status).toBe(401);
  });

  it("affiliate order attribution requires authentication", async () => {
    expect((await call("/api/v1/affiliate/attribute-order", undefined, {
      method: "POST", body: JSON.stringify({ p_order_id: "00000000-0000-0000-0000-000000000000", p_click_token_hash: "a".repeat(64) })
    })).status).toBe(401);
  });

  it("affiliate statement requires authentication", async () => {
    expect((await call("/api/v1/affiliate/statement")).status).toBe(401);
  });

  it.skipIf(!userToken)("admin affiliate program decision rejects malformed identifiers", async () => {
    expect((await call("/api/v1/admin/affiliate-programs/not-a-uuid/decision", userToken, {
      method: "POST", body: JSON.stringify({ p_decision: "approved", p_reason: "valid review reason" })
    })).status).toBe(400);
  });

  it("admin affiliate program queue requires authentication", async () => {
    expect((await call("/api/v1/admin/affiliate-programs")).status).toBe(401);
  });

  it("admin affiliate program decision requires authentication", async () => {
    expect((await call("/api/v1/admin/affiliate-programs/not-a-uuid/decision", undefined, {
      method: "POST", body: JSON.stringify({ p_decision: "approved", p_reason: "valid review reason" })
    })).status).toBe(401);
  });

  it("affiliate finance reconciliation requires authentication", async () => {
    expect((await call("/api/v1/admin/affiliate-reconciliation")).status).toBe(401);
  });

  it("seller commission statement is protected", async () => {
    expect((await call("/api/v1/seller/statement")).status).toBe(401);
  });

  it("seller payout history is protected", async () => {
    expect((await call("/api/v1/seller/payouts")).status).toBe(401);
  });

  it("seller application status is protected", async () => {
    expect((await call("/api/v1/seller/application")).status).toBe(401);
  });

  it("seller application submission is protected", async () => {
    expect((await call("/api/v1/seller/application", undefined, {
      method: "POST", body: JSON.stringify({ business_name: "Test Shop" })
    })).status).toBe(401);
  });

  it("admin seller review queue is protected", async () => {
    expect((await call("/api/v1/admin/sellers")).status).toBe(401);
  });

  it("admin seller verification is protected", async () => {
    expect((await call("/api/v1/admin/sellers/00000000-0000-0000-0000-000000000000/verification", undefined, {
      method: "POST", body: JSON.stringify({ decision: "approved", reason: "verified seller" })
    })).status).toBe(401);
  });

  it("customer digital delivery list is protected", async () => {
    expect((await call("/api/v1/customer/digital-deliveries")).status).toBe(401);
  });

  it("refund completion requires authentication", async () => {
    expect((await call("/api/v1/admin/refunds/00000000-0000-0000-0000-000000000000/complete", undefined, {
      method: "POST", body: JSON.stringify({ p_provider_reference: "ref-1234", p_proof_uri: "https://example.com/proof", p_reason: "provider confirmed" })
    })).status).toBe(401);
  });

  it("finance reconciliation requires authentication", async () => {
    expect((await call("/api/v1/admin/finance/reconciliation")).status).toBe(401);
  });

  it("admin refund queue requires authentication", async () => {
    expect((await call("/api/v1/admin/refunds")).status).toBe(401);
  });

  it("admin payout queue requires authentication", async () => {
    expect((await call("/api/v1/admin/payouts")).status).toBe(401);
  });

  it("admin order queue requires authentication", async () => {
    expect((await call("/api/v1/admin/orders")).status).toBe(401);
  });

  it.skipIf(!userToken)("admin finance queues reject invalid status filters", async () => {
    for (const path of ["/api/v1/admin/refunds?status=unknown", "/api/v1/admin/payouts?status=unknown", "/api/v1/admin/orders?status=unknown"]) {
      const response = await call(path, userToken);
      expect([400,403]).toContain(response.status);
    }
  });

  it("release mode requires all role-specific test sessions", () => {
    if (process.env.RELEASE_GATE === "true") {
      expect(userToken, "TEST_USER_ACCESS_TOKEN is required").toBeTruthy();
      expect(otherUserToken, "TEST_OTHER_USER_ACCESS_TOKEN is required").toBeTruthy();
      expect(financeToken, "TEST_FINANCE_ADMIN_ACCESS_TOKEN is required").toBeTruthy();
    }
  });
});
