# Payment, order and seller payout security matrix — 2026-12-20

**Status: read-only source review and test plan. No database writes, payment calls, transfers, migrations, or production activation were performed.**

## 1. Payout RPC — confirmed release blocker

Source: `supabase/migrations/20261220000900_seller_payout_requests.sql`.

### Protections present
- Only authenticated users can call the request/cancel/admin payout RPCs; anon and PUBLIC execution is revoked.
- Payout request checks an active seller profile and positive amount.
- It locks the seller payable ledger account, computes accrued payable, subtracts open reservations, and rejects excess requests.
- A partial unique index permits only one open requested/approved payout per seller.
- Seller can cancel only their own still-requested payout.
- Admin action locks the payout row and permits only requested→approved/rejected and approved→paid.
- Mark-paid requires a transfer reference, locks the seller payable account, checks balance, posts a balanced ledger journal, and uses a unique transfer reference.
- Browser roles cannot directly insert/update/delete payout rows or ledger history.

### Confirmed gap
The same `admin_review_seller_payout` RPC handles both `approve` and `mark_paid`. It writes `reviewed_by=auth.uid()` during approval, but the paid branch does not compare the current actor with the original approver. It overwrites `reviewed_by` with the settlement actor. Therefore one admin can approve and mark the same payout paid.

The maker-checker SQL and design files are drafts for a different schema generation in parts; they are not applied migrations for the main branch. Do not apply the Staging draft blindly. The main release assertion already expects `approved_by`, `paid_by`, `rejected_by`, append-only payout events and a distinct settlement actor. Those requirements are not present in migration 009, so the release gate must remain blocked until a reviewed main-schema migration implements them.

## 2. Payment posting — guarded but not ready for real payments

Source: `supabase/migrations/20261220000300_orders_delivery_ledger.sql`.

- `record_verified_order_payment` rejects calls unless JWT role is `service_role`; browser-role execute grants are revoked.
- It locks the order, checks pending-payment state, BDT currency and exact amount, rejects a mismatched retry, and returns the original payment row for an exact retry after the order is paid.
- It creates payment and ledger records, allocates the supplied commission across sellers deterministically in integer minor units, checks order totals, and verifies journal balance.
- Unique provider/reference and one-verified-payment-per-order constraints provide important duplicate protection.

### Confirmed gaps / decisions
- No provider webhook handler or signature-verification implementation is present in this migration. The comment describes what a future trusted backend must do; it is not proof that webhook verification exists.
- The RPC accepts `p_commission_minor` from the trusted service-role caller. It does not calculate commission from an owner-approved rate or versioned policy.
- Therefore a technically balanced journal could still use a commercially unauthorized commission amount. No commission percentage may be guessed or hardcoded.
- Do not expose service-role credentials in the frontend. Keep payment posting disabled until provider verification, commission policy, isolated tests and explicit activation approval exist.

## 3. Order lifecycle

- `create_order` accepts only active customer accounts, validates item count/quantity, reads prices and seller IDs from published database products, rejects own-product purchases and creates unpaid drafts.
- Customer cancellation is restricted to their own `pending_payment` order.
- Admin progression is limited to paid→processing/completed and processing→completed, with row locking and status audit context.
- No refund request/approval/completion workflow exists in main migrations 001–009. An enum value named `refunded` is not a refund implementation.
- Refund execution and download-entitlement revocation must remain disabled until the owner approves full/partial refund scope, evidence, accounting and access-revocation policy.

## 4. Required isolated runtime test matrix

Use an isolated database and separate controlled JWT identities only after the canonical schema is approved. Do not use production users or real money.

| Area | Test | Expected result |
|---|---|---|
| Payout request | Seller requests above payable | Rejected |
| Payout request | Two concurrent requests for same seller | No over-reservation; one open request only |
| Payout ownership | Seller A reads/cancels Seller B request | Denied / no row changed |
| Payout approval | Customer or seller invokes admin review | Denied |
| Maker-checker | Finance A approves; Finance A marks paid | Must be rejected (currently not enforced by migration 009) |
| Maker-checker | Finance B marks paid after Finance A approval with verified evidence | Allowed exactly once after reviewed implementation |
| Settlement replay | Same payout marked paid twice concurrently | One journal only |
| Settlement reference | Reuse transfer reference | Rejected |
| Settlement integrity | Debit/credit totals and seller payable | Balanced and reduced exactly once |
| Payment auth | anon/authenticated invokes payment-posting RPC | Denied |
| Payment amount | Verified amount differs from order total | Rejected |
| Payment idempotency | Exact provider/reference/amount retry | Original payment result; no duplicate journal |
| Payment replay mismatch | Same provider/reference with different amount | Rejected |
| Payment duplicate | Different reference for already-paid order | Rejected |
| Commission | Missing approved policy / altered caller commission | Must be blocked by future policy enforcement (not implemented) |
| Webhook | Invalid signature, wrong order, wrong amount, replay | Trusted backend rejects before RPC call |
| Order lifecycle | Customer cancels another customer's unpaid order | No row changed |
| Order lifecycle | Admin attempts invalid status jump | Rejected |
| Refund | Request/approve/complete/refund replay | Not available in main schema; must remain disabled |

## 5. Work required before activation

1. Confirm one canonical schema generation and frontend contract.
2. Prepare a main-schema maker-checker migration with separate approval/settlement actor columns, append-only event history, actor inequality check, immutable audit trigger, and one-time ledger settlement.
3. Review and test that migration against the exact main migrations in an isolated PostgreSQL database.
4. Add a versioned owner-approved commission policy and server-side deterministic calculation.
5. Implement and verify a selected provider's webhook signature/idempotency flow in a trusted backend; no provider is selected now.
6. Design a complete refund lifecycle and digital entitlement revocation policy.
7. Run the release assertions and cross-user/concurrency/browser tests in the isolated environment.
8. Obtain explicit approval before any live schema change, provider activation, payment, or payout.

## 6. Current disposition

- Payouts: **BLOCKED** — same-admin approve/mark-paid gap.
- Customer payments: **BLOCKED** — no provider webhook implementation and no approved commission policy.
- Refunds: **NOT IMPLEMENTED**.
- Order draft/progression source: **static source-reviewed; runtime untested**.
- Production readiness: **NOT READY**.
