# Staging refund approval ledger blocker — 2026-12-21

**Status: read-only finding and design gate. No live database changes.**

## Live function evidence

A read-only `pg_get_functiondef('public.admin_review_refund(uuid,text,text)')` inspection of project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`) returned the current function body.

The live function:
- requires an authenticated finance administrator;
- accepts only `approved` or `rejected` with a reason;
- locks the refund row and requires status `requested`;
- prevents the requester from reviewing their own refund;
- updates refund status and `approved_by`;
- inserts a `refund_reviews` record.

It does **not** lock the original payment/order, reserve cumulative refundable balance, or post a journal entry to create the `refunds_payable` liability.

The current draft `admin_complete_refund` later debits `refunds_payable` and credits `cash_clearing`. The disposable integration test currently seeds the refund liability explicitly because the live approval RPC does not create it.

## Why this is not safe to patch by guessing

A refund approval must determine which original payment allocations are being reversed. The current Staging order/payment/commission records do not establish a complete, immutable allocation snapshot across:
- seller payable;
- platform commission/revenue;
- any provider fee or other deduction.

Crediting `refunds_payable` without an evidence-backed debit allocation would create an unbalanced or economically incorrect representation. Debiting `cash_clearing` merely to balance the new liability would incorrectly increase the clearing asset. Reusing an unrelated expense/revenue account would also fabricate accounting treatment.

Therefore, do not add a guessed journal entry to `admin_review_refund`.

## Required prerequisites

1. Define and persist an immutable payment allocation snapshot at verified payment approval: gross captured amount, seller net earning per seller, platform share, currency, fee/tax/discount treatment, and the policy version used.
2. Define refund allocation from that snapshot, including proportional partial-refund rounding and deterministic residual handling.
3. At refund approval, lock payment/order/refund rows and reserve the remaining refundable amount so concurrent approvals cannot exceed the captured amount.
4. Post a balanced approval/reservation journal using the original allocation snapshot, with one idempotency key per refund.
5. At provider completion, settle the approved refund liability exactly once and apply only the commission reversal delta to the same seller-payable account used by payout settlement.
6. If seller funds have already been paid out, fail closed until the owner chooses a documented clawback/receivable, future-earnings offset, or platform-funded-loss policy.
7. Test concurrent refund approvals, duplicate approval/completion, partial-refund cumulative arithmetic, payout/refund races, and ledger balance in a disposable PostgreSQL fixture.

## Current validated scope

GitHub Actions run #589 completed successfully for the current PR head:
- static checks;
- migration release gate;
- full-schema PostgreSQL release gate;
- Staging-specific payment earning, payout balance, partial-refund delta, and concurrent settlement tests;
- payout maker-checker PostgreSQL tests.

This validates the committed draft/test fixtures, not the live Supabase project. No live DDL/DML, money movement, provider setup, or feature-flag enablement was performed.

## Release decision

Keep refunds, payouts, and digital delivery disabled in production until the payment allocation snapshot and refund approval accounting are implemented and independently reviewed. The owner must choose the commercial refund/commission/fee policy before production accounting behavior can be finalized.
