# Staging Seller Payable Ledger Design Constraints (2026-12-21)

## Scope

Read-only review of live Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`) to establish what a safe seller-earnings journal implementation would require. No live SQL writes, no migration, and no money movement were performed.

## Current live ledger shape

Tables and relevant columns:

- `ledger_accounts(id, account_code, account_name, account_type, owner_user_id, currency, is_active)`
- `journal_entries(id, idempotency_key, source_type, source_id, description, posted_by, posted_at)`
- `journal_lines(id, journal_entry_id, account_id, debit_paisa, credit_paisa, created_at)`
- `commissions(id, order_id, seller_id, amount_paisa, rate_bps, status)`
- `commission_adjustments(id, commission_id, refund_id, amount_paisa, reason)`
- `payouts(id, seller_id, idempotency_key, amount_paisa, status, proof_uri, reviewed_by, reviewed_at, paid_at)`

Important constraints:

- `ledger_accounts.account_code` is globally unique, not unique per owner. A seller-specific account therefore needs a deterministic unique code or a schema change to a composite uniqueness rule; this must be designed before inserting per-seller accounts.
- Account types are limited to `asset`, `liability`, `equity`, `revenue`, and `expense`.
- Journal entries have a unique idempotency key.
- Journal lines require exactly one positive debit or credit amount.
- Deferred balance-guard triggers enforce balanced journal entries.
- Journal entries and lines have immutable update/delete triggers. Corrections must be reversal entries, never edits.
- Live account catalog contains only `advertising_revenue` (revenue), `cash_clearing` (asset), `refunds_payable` (liability), `seller_commission_reversal` (expense), and `sponsored_promotion_revenue` (revenue). There is no seller-specific payable account and no general platform commission-revenue account in the inspected catalog.
- Current inspected live journal entry and line counts are zero. The finance/payment/commission/payout status aggregate queries returned no grouped rows in this snapshot; do not interpret this as a permanent guarantee that data cannot later appear.

## Required accounting lifecycle (design target, not yet implemented)

For a confirmed customer payment on a seller order, a complete accounting design must distinguish at least:

1. Gross customer funds received.
2. Platform commission earned.
3. Net amount owed to the seller.
4. Any payment-provider fee, tax, discount, withholding, or other deduction (if applicable).

A possible simple BDT model, only if owner policy confirms that the payment amount and commission are final and there are no additional fees/taxes, is:

- Payment recognition: Debit cash-clearing for gross captured amount; Credit seller payable for net seller earnings; Credit platform commission revenue for commission.
- Seller payout settlement after independently verified external provider transfer: Debit seller payable; Credit cash-clearing for the exact settled amount.
- Refund: must reverse the customer-facing liability/cash side and allocate the refunded amount between seller payable and platform commission according to an approved refund policy. The current Staging refund journal does not by itself establish a complete seller-payable reversal model.

This model must not be coded as a live migration until the accounting policy is explicitly approved.

## Blocking owner-policy questions

The following decisions change the ledger math and must be resolved before a final implementation:

1. Is platform commission recognized only after a payment is verified and approved?
2. On a full refund, is the platform commission fully reversed?
3. On a partial refund, is commission reversed proportionally to the refunded gross amount, or is there another rule for discounts, fees, tax and rounding?
4. If a seller has already been paid before a refund, should the system create a negative seller balance/receivable, reserve future earnings, or require manual recovery? Do not silently claw back money.
5. Which actor may approve a refund, and which different finance admin may confirm the provider refund?
6. What provider evidence/reference uniquely proves a real transfer or refund, and how is duplicate webhook/provider delivery prevented?

## Technical implementation gates

When policy is approved, build and test the following in a disposable Staging-shaped database first:

- Seller account identity: one stable liability account per seller with collision-proof code and unique constraints.
- Payment recognition: transactionally approve payment, create/approve commission, post exactly one balanced journal with a stable payment idempotency key, and reject mismatched payment/order/seller/currency/commission amounts.
- Payout reservation: reserve available payable under row/advisory locks; prevent overdraw under concurrent requests.
- Payout settlement: require a different finance admin from the approver, verified external transfer proof/reference, exact amount, and one balanced journal with a payout-specific idempotency key.
- Refund reversal: lock payment/order/commission and serialize all refunds for the payment; calculate the *incremental* commission delta (new cumulative target minus previously posted adjustments), not the cumulative target again; require distinct approval/completion actors; write a balanced reversal journal.
- Reconciliation: per-seller opening payable + recognized earnings - refunds/adjustments - settled payouts = closing payable; separately verify every journal balances and every approved payment/payout/refund has exactly one expected journal.
- Negative-path tests: wrong role, wrong seller, mismatched amount, duplicate idempotency key, missing ledger account, same maker/checker, concurrent payout/refund, over-refund, overdraw, and provider-reference reuse.

## Current release posture

- Seller payable accounting lifecycle is **not complete** in live Staging.
- The live payment approval RPC does not post seller payable recognition.
- The live payout RPC does not post a complete seller-payable settlement journal and lacks maker-checker separation.
- The live refund completion flow has the cumulative commission-adjustment defect and lacks distinct completion actor enforcement.
- Do not enable payout settlement, refunds, or digital transfer based on this review.
- Existing GitHub CI tests cover disposable payment recognition, payout maker-checker, refund commission delta, and concurrency scenarios. Those tests validate the draft/test schema only, not live Staging.

## Evidence

- Live Staging table columns, constraints, triggers, account-code catalog and aggregate counts, read 2026-12-21.
- `docs/COMBINED_RELEASE_AUDIT_2026-12-21.md`
- `docs/STAGING_SECURITY_DEFINER_RPC_AUTHORIZATION_MATRIX_2026-12-21.md`
- `supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql`
- `supabase/tests/staging_refund_completion_delta_runtime.sql`
