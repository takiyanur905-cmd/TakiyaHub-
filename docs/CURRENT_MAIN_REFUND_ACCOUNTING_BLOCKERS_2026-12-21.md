# Current Marketplace refund-accounting blockers — 2026-12-21

## Scope and evidence

This note describes the current Marketplace Live schema in Supabase project `botosranvfrifjfudbtc` as inspected read-only on 2026-12-21. It is not a migration or a release authorization.

The current public schema contains the Marketplace tables for profiles, seller applications, products, orders, order items, ledger accounts/transactions/entries, payment records, product files, order status events, seller payout requests/events, and seller application documents. It does not currently contain a refund-request/refund-review/refund-completion table or a refund lifecycle RPC.

The current payment-recognition RPC is:

`public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)`

It requires the trusted service role, validates the captured amount/currency/order, creates a verified payment record, posts a balanced ledger transaction, and allocates total Seller NET to each seller by gross line value using Largest Remainder with seller UUID as deterministic tie-break. It credits seller-specific BDT liability accounts. Under the currently approved 0% commission policy, the total Seller NET equals the captured order amount.

The current payout RPCs are:
- `request_seller_payout(bigint,text)`: locks the seller's active BDT liability account, reads its ledger balance, subtracts requested/approved payout reservations, and rejects requests exceeding the available amount.
- `admin_review_seller_payout(uuid,text,text,text)`: maker/checker approval and externally evidenced settlement; locks the same liability account and posts a balanced payout journal.

## Confirmed owner policy to preserve

- Seller NET is a seller payable liability, not Marketplace income.
- If a seller has already been paid and a later refund reverses earned Seller NET, a negative Seller Payable balance is permitted.
- Future verified Seller NET credits the same liability and therefore offsets the negative balance before additional payout availability exists.
- A refund reversal must lock the same seller liability account used by payout operations and must not consume amounts reserved by requested/approved payouts.
- Multi-seller allocation uses Largest Remainder with deterministic seller UUID tie-break.
- Each customer refund request applies to exactly one order item/product. Different products in the same order require separate requests, even when they share the same review class.
- Digital-product refund requests must be filed no later than seven calendar days after order creation at the same Asia/Dhaka local wall-clock time. Accessed digital files may require exception review, but that review path does not extend the filing deadline.
- A settled refund revokes digital download entitlement only for the refunded order item; other products in the same order retain their entitlement.

## Why the historical Staging refund SQL cannot be reused

The historical Staging branch uses a different schema generation (including `journal_lines`, `owner_user_id`, `account_code`, and legacy refund/payment entities). Current Marketplace uses `ledger_entries`, `seller_id`, `code`, `payment_records`, `orders`, and `order_items`. The Staging SQL is a policy/test reference only; it is not a safe migration source for current Main or Live.

## Required design before a current-Main refund implementation

1. Add an immutable payment/item allocation snapshot or equivalent deterministic calculation inputs so each refund can identify the exact seller gross and Seller NET portion being reversed.
2. Implement item-level refund request/review state and captured-payment cumulative reservation, with per-item caps and idempotency.
3. Obtain an explicit accounting decision for the debit side of refund approval/liability recognition. The current Marketplace chart of accounts must not be guessed or repurposed: the owner/accountant must choose contra-revenue/sales-returns versus an expense classification and approve the account code/type.
4. At provider-confirmed completion, settle the approved customer refund liability exactly once, and apply only the incremental cumulative Seller NET reversal to each seller's same BDT liability account.
5. During Seller NET reversal, lock the same seller liability row as payout, subtract open payout reservations, and permit a negative liability only for the already-paid-out debt-recovery case approved by the owner.
6. Future verified Seller NET should credit that same liability. Payout availability must remain limited to positive ledger balance less open payout reservations.
7. Add disposable full-schema PostgreSQL tests for partial-refund cumulative rounding, multi-seller allocation, duplicate/concurrent refund completion, refund-vs-payout race, reserved payout protection, negative Seller Payable after prior payout, and future NET debt offset.
8. Independently review all privileged RPC authorization paths and keep refund/payout/digital delivery release gates disabled until the applicable approvals and release checks pass.

## Release and safety status

- This is documentation only.
- No Live DDL/DML, migration, feature-flag change, payment/refund/payout, provider action, deployment, or money movement was performed.
- Do not merge or apply this note as a migration.
- Do not enable refunds until the accounting classification and current-Main refund lifecycle are implemented and independently reviewed.
