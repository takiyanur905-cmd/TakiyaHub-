# TakiyaHub primary database — refund migration preflight (2026-12-21)

**Status: DRAFT / READ-ONLY AUDIT. Do not apply this document as a migration. No database changes were made.**

Target audited: primary marketplace Supabase project `botosranvfrifjfudbtc`. The staging project is not the target for this contract. No customer, order, payment, or payout rows were present in the earlier audit baseline, so the findings below are structural rather than live transaction tests.

## Verified accounting model

- `orders` stores `subtotal_minor`, `commission_minor`, `total_minor`; `order_items` stores seller-specific gross line totals.
- `payment_records` has one verified payment per order, provider/reference uniqueness, and statuses `verified`, `refunded`, `partially_refunded`.
- `ledger_accounts` includes one seller payable account per seller (unique partial index on `seller_id`), and ledger entries enforce one-sided positive debit/credit.
- Seller payable is a liability balance calculated as credits minus debits. Existing verified payment posting debits payment clearing (code 1000), credits each seller payable with seller gross less the allocated commission, and credits marketplace commission income (code 4000).
- `ledger_transactions` has a unique partial index on `(reference_type, reference_id)`, suitable for an idempotent refund journal keyed by refund ID.
- Ledger transactions and entries are immutable by triggers. Payout requests have an append-only event capture trigger.
- Existing payout settlement requires a distinct administrator from the approver and an external transfer reference. It debits seller payable and credits payment clearing.
- Existing multi-seller commission allocation in `record_verified_order_payment` uses Largest Remainder with seller UUID as deterministic tie-break.

## Refund design constraints

1. Refund requests must bind to the authenticated order owner; admin review and completion must use explicit admin authorization.
2. All cumulative refund calculations must serialize on the order row and lock the relevant seller payable accounts in deterministic seller UUID order. This is necessary to coordinate with payout reservation/settlement and avoid double-spending seller payable.
3. Each refund must be capped by verified payment amount less prior approved/completed refund amounts. Retry/idempotency must be keyed by stable refund ID and ledger reference uniqueness.
4. Multi-seller refund gross allocation must use cumulative Largest Remainder allocation against each seller's original gross. Commission reversal must use the order's already-recorded commission amount and cumulative pro-rata integer allocation; do not invent a commission rate.
5. Journal for a completed refund should debit seller payable for seller net refund, debit marketplace commission income for commission reversal, and credit payment clearing for the total refund. The journal must balance exactly. This must not introduce an unrelated `refunds_payable` account.
6. A refund may be marked completed only after an administrator records an externally verified provider refund reference/proof. No automatic provider API is assumed.
7. Refund completion after seller payout may make seller payable negative. Future verified sales must credit the same liability account, naturally offsetting the negative balance before further payout is allowed.
8. Refund request, review, rejection, processing, completion, failure/cancellation and all actors/references need append-only audit events. Client roles must not directly write financial status or ledger rows.
9. Digital-file entitlement revocation after refund is a separate required integration gate; do not claim it is implemented until the actual download/entitlement function is inspected and tested.
10. Do not enable any refund, payout, or digital-transfer frontend feature as part of this draft.

## Primary database security audit finding

Supabase security advisors currently report 14 authenticated-callable SECURITY DEFINER functions. A direct ACL read confirms those functions are executable by `authenticated` and `postgres`, but not `anon` or `PUBLIC`. This is not by itself proof of a vulnerability: many functions intentionally serve authenticated workflows and must perform internal identity/role checks. It does require function-by-function authorization review, especially:
- `admin_advance_order`
- `admin_review_seller_payout`
- `apply_as_seller`
- `can_read_digital_product_file`
- `cancel_seller_payout_request`
- `cancel_unpaid_order`
- `create_order`
- `get_entitled_product_file`
- `get_seller_order_items`
- `get_seller_payable_summary`
- `is_admin`
- `request_seller_payout`
- `review_product_listing`
- `review_seller_application`

The remaining SECURITY DEFINER trigger/helper functions are postgres-only; the verified payment posting function is postgres/service_role only.

## Outstanding pre-migration gates

- Inspect complete definitions of all functions above that affect order, refund, seller identity, and digital entitlement authorization.
- Inspect all existing table grants, enum transitions, order status trigger behavior, and payment status update path.
- Confirm the payout request/settlement lock protocol and reservation states against the final refund lock protocol.
- Build an isolated disposable PostgreSQL test harness with the exact primary schema and run concurrency, idempotency, rounding, maker-checker, balanced-ledger, partial/full refund, and post-payout debt recovery tests.
- Add frontend refund UI only after backend schema/RPC contract and security tests pass.
- No authenticated test users or live marketplace transactions were available in the audited baseline.

## Explicit non-actions

No SQL was applied to either Supabase project. No migrations were run. No frontend config or feature flags were changed. No merge, pull request, or deployment was performed. This document is a preflight record only.
