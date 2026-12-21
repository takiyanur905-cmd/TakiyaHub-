# TakiyaHub refund accounting and release policy gate

Status: **SELLER NET ALLOCATION, FUTURE-EARNING DEBT RECOVERY, AND CUSTOMER REFUND ELIGIBILITY POLICY APPROVED. Main-schema refund lifecycle is a branch-only draft with disposable PostgreSQL runtime coverage. Provider integration and technical download/delivery evidence remain release blockers.**

This is a policy and implementation record. It does not authorize live migrations, provider calls, money movement, or acceptance of customer funds.

## Owner-approved accounting rules

1. Under the initial owner-approved 0% Marketplace commission policy, total Seller NET equals captured BDT gross for the current order contract. `orders.commission_minor` and the payment RPC's `p_commission_minor` represent total Seller NET payable in branch migration 013; they are not Marketplace revenue.
2. For multi-seller orders, allocate Seller NET proportionally to each seller's gross line value. Allocate leftover paisa deterministically using Largest Remainder, with seller UUID as tie-break.
3. For a partial refund, reverse Seller NET proportionally against the original captured gross using the cumulative target:
   `seller_NET_reversal_target = floor(original_seller_NET * cumulative_completed_refunds / captured_gross)`.
4. Post only the incremental difference between the new cumulative target and prior Seller NET adjustments. For multi-seller orders, calculate cumulative per-seller targets with Largest Remainder so the seller targets sum exactly to cumulative refund gross.
5. Seller NET is seller payable, never Marketplace revenue. The initial 0% contract has no retained residual. Do not silently introduce a fee, commission, tax, shipping or discount component.
6. If a seller has already withdrawn the affected earnings, the Seller Payable ledger may become a debit balance (seller debt). Future Seller NET credits offset the entire debit balance before any further payout request or settlement.
7. Original payment and journal entries remain immutable. Refunds post new balanced, idempotent reversal journals in integer BDT paisa.
8. Any future commission rate or accounting formula change requires fresh owner approval.

## Main-schema implementation draft

Branch-only SQL: `supabase/ops/drafts/main_schema_refund_lifecycle_2026-12-21.sql`.

The draft adds:
- `refund_requests`: customer request, review and provider-confirmation state.
- `refund_events`: actor-attributed audit trail.
- `refund_seller_adjustments`: per-refund, per-seller incremental Seller NET reversals.
- `request_order_refund`: customer-owned, payment-locked request creation and amount reservation.
- `admin_review_order_refund`: active-admin approval/rejection.
- `admin_complete_order_refund`: distinct-admin completion after an external refund has already been confirmed, evidence/reference checks, cumulative cap, per-seller Largest Remainder deltas, balanced journal and payment/order state update.

The draft is applied only to disposable PostgreSQL in CI after canonical migrations 001–013. It is not a canonical migration and is not applied to either Supabase project. The Main-schema runtime test is `supabase/tests/main_schema_refund_lifecycle_runtime.sql`.

## Current technical safeguards and boundaries

- Refunds apply only to verified BDT captured payments whose original payment journal reconciles to the captured amount and Seller Payable credits.
- Requested, approved and completed refund amounts reserve against the captured payment, preventing concurrent over-reservation.
- Completion locks the original payment row; cumulative completed refunds cannot exceed captured gross.
- Two different active administrators are required for approval and provider-confirmed completion.
- Provider refund references are unique; completion is status-guarded and journal reference is unique.
- Every refund journal debits per-seller Seller Payable and credits BDT cash clearing for the same amount.
- Negative Seller Payable remains a debt; subsequent sale credits offset it before payout becomes available.
- Owner-approved eligibility: (a) digital products may be requested within 7 calendar days of the order date only if no download has occurred; (b) services may be requested while not yet delivered; (c) after a digital download or completed service, requests are not automatically eligible and require a documented complaint and special Admin review. This is an eligibility policy, not an automatic refund promise.
- Current SQL draft still accepts only `paid` or `processing` orders and does not yet enforce the 7-day window or a durable download-event check. Keep refund execution fail-closed until order-item delivery type, download evidence, service-delivery state, and special-review workflow are represented and tested. Do not infer that a missing download log proves no download occurred.
- Full refund changes order status to `refunded`; partial refund leaves order status unchanged. The effect on previously downloaded digital content and partial-refund entitlements still needs explicit owner/business approval.
- No provider is connected. The completion RPC records an externally completed refund; it does not send money or call a provider.

## Remaining technical/provider decisions

The owner has approved the eligibility policy below; do not reinterpret it. Remaining work is to implement and verify durable evidence and workflow controls. Do not infer missing download or delivery evidence.
- Technical evidence and implementation of the approved 7-day/not-downloaded and not-yet-delivered eligibility checks.
- Complaint intake and special Admin review workflow for already-downloaded digital products or completed services.
- Treatment of previously downloaded content after partial/full refund; no retroactive deletion of a customer's local copy can be guaranteed.
- Provider fees, chargebacks, provider reversals, taxes, shipping, discounts and any non-Seller components if introduced later.
- Provider choice, contract, supported refund API/webhooks, settlement timing and all BDT costs.
- Seller dispute, notice, debt write-off and persistent negative-balance process.

## Required release tests

1. Original payment journal reconciles to captured gross and per-seller Seller NET.
2. One partial refund and multiple partial refunds produce exact cumulative deltas without rounding drift.
3. Full refund reverses the complete original Seller NET and updates payment/order state.
4. Concurrent request/completion attempts cannot over-reserve or over-refund.
5. Refund completion is idempotent and cannot duplicate provider reference or ledger journal.
6. Same-admin completion is rejected; a different active admin is required.
7. Refund after payout creates seller debt; future Seller NET offsets the debt before another payout can be requested.
8. Cross-customer refund visibility is denied by RLS; anon cannot execute refund RPCs.
9. Every journal balances; payment/refund subledger reconciles to the general ledger.
10. Real Auth/JWT, Storage, provider sandbox, browser and independent accounting/security tests pass.

## Release boundary

- PR #4 remains Draft/Open. The Main refund SQL and tests are branch-only until CI completes and independent review is done.
- No live migration, schema, RLS/grant, account, payment, refund, payout, provider or paid-service change is authorized by this draft.
- Do not accept live customer funds or enable payout settlement until every applicable release gate passes and the owner separately approves Live rollout.


## Static release-gate safeguard labels

- seller recovery after payout: a refund reversal that exceeds current Seller Payable becomes seller debt; future Seller NET credits repay it before payout.
- cumulative provider-confirmed refunds: requested, approved and completed amounts reserve against the captured payment; confirmed totals cannot exceed captured gross.
- balanced reversing journal: each completed refund debits Seller Payable by the exact cumulative-delta allocation and credits cash clearing by the same amount.
- entitlement: full refund blocks future digital-file access through the refunded order state; partial-refund access and previously downloaded content remain subject to the unresolved entitlement policy.
