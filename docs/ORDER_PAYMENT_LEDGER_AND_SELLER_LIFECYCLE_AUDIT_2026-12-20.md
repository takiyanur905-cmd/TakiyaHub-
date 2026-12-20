# Order, Payment, Ledger and Seller Lifecycle Audit — 2026-12-20

## Scope
Read-only source review of the active marketplace migration sources and frontend contract on `main`. No SQL was applied to any Supabase project. No payment provider, customer collection, seller payout, or production deployment was activated.

## Confirmed source protections
1. `create_order(jsonb)` requires an authenticated active customer, limits the basket to 1–20 unique products, validates quantities, derives price/seller/delivery details from database rows, locks product and seller-profile rows in deterministic product-ID order, and only accepts published products whose seller profile is active and has the seller role.
2. The order header and line snapshots are created in one database transaction. Browser-supplied prices and seller IDs are not trusted.
3. `cancel_unpaid_order(uuid)` only updates the authenticated customer's own `pending_payment` order. It does not cancel paid orders.
4. `record_verified_order_payment(...)` is granted only to `service_role`; browser roles are explicitly revoked. It locks the order row, accepts only `pending_payment`, checks BDT and exact order amount, rejects a mismatched retry or a different reference after payment, and relies on unique provider/reference, one-verified-payment-per-order, and unique order-payment-ledger-reference constraints.
5. Payment posting writes the payment record and journal, validates order-line totals, allocates commission using deterministic largest-remainder distribution, checks each seller's commission does not exceed seller gross, checks the journal is balanced, and only then marks the order paid. A transaction error rolls back the whole function call.
6. Ledger transaction and entry rows have update/delete rejection triggers. Corrections must use a separately reviewed reversing journal; posted history must not be edited.
7. `admin_advance_order` is admin-only, row-locks the order, permits only paid → processing/completed and processing → completed, and writes a status event with the optional admin note.
8. The public product read policy and order-creation RPC both check seller role/active status. The product-approval RPC also checks the seller's active status and, for digital products, verifies that a real private Storage object exists.
9. Digital-file upload/download is deliberately disabled in the current frontend until a server-side delivery design and runtime security tests are complete.

## CI failure diagnosis and correction
The latest prior static-check job failed because `scripts/check.js` searched for the malformed SQL function terminator `end $;` when extracting the payment and cancellation functions. The actual PL/pgSQL source ends with `end $$;`. The checker was corrected to search for the exact delimiter in commit `7df31c07a5b6931b772b68b07f52cb8f922cd422`. A new Actions run was queued at audit time; its result must be checked before claiming the static checks pass.

The separate migration-release gate is expected to remain blocked: active payout migration 009 does not yet enforce two-person maker-checker settlement. The more complete maker-checker SQL is draft-only and must not be treated as active or applied without legacy-row evidence review.

## Required staging runtime acceptance tests (not yet run)
- Two concurrent requests for the same order: exactly one payment record and one journal; the second request returns the same result only for an exact retry.
- Same provider reference reused with a different order or amount: rejected without ledger mutation.
- Two different references for the same order: at most one verified payment can post.
- Cancel and payment racing on the same pending order: exactly one state transition wins; no cancelled order receives a payment journal.
- Invalid currency, wrong amount, commission above gross, missing accounts, or unbalanced journal: full transaction rollback.
- Multi-seller commission: sum of seller payable credits plus platform commission equals the order total; no seller commission exceeds its own gross; deterministic tie-break is stable.
- Inactive seller racing order creation or listing approval: no newly created order or newly published listing can rely on a deactivated seller.
- Unauthorized customer/admin and browser roles: cannot invoke privileged payment posting, mutate orders, or read another seller's payout/ledger data.

## Remaining release blockers
- Active payout migration must enforce separate approver and payer identities, immutable actor/time evidence, and a mandatory rejection reason. Existing legacy approved/paid/rejected rows need evidence-backed preflight; do not fabricate actors or timestamps.
- Commission rate/policy is not owner-approved or versioned. Do not hardcode a percentage or activate payment collection until the policy and trusted webhook verification are approved.
- Refund/chargeback lifecycle is not implemented. Do not use unpaid cancellation for paid orders and do not claim refunds are supported.
- Digital delivery requires server-side entitlement, file validation, expiry/download controls, refund/suspension policy, and runtime replay/cross-customer/concurrency tests.
- The canonical marketplace schema is not applied to either live Supabase project; primary and staging schema generations differ. No frontend database configuration should be activated until the canonical schema is reconciled and independently reviewed.
- Real browser tests, two-account tests, PostgreSQL execution, RLS cross-user tests, and a full release-gate pass remain outstanding.

## Operating rule
This audit is source evidence, not a penetration test, SQL execution, accounting certification, or production readiness approval. Keep payments, payouts, file delivery, and production writes disabled until the blockers above are closed and independently tested.
