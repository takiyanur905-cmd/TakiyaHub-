# TakiyaHub canonical finance and settlement plan

Status: design plan on the isolated `finance-settlement-main-schema` branch. This is not a migration and does not change any Supabase database.

## Canonical basis

The owner approved the GitHub Main Schema as the canonical Marketplace schema on 2026-12-21. It is the correct base for the agreed multi-seller model: `orders`, `order_items`, seller-specific liability accounts, immutable balanced ledger entries, and deterministic Largest Remainder commission allocation.

Do not use the older Staging-shaped payout/refund SQL drafts as production migrations. Their `payments`, `commissions`, `journal_entries`, `journal_lines`, and `owner_user_id` model does not match the canonical Main Schema's `payment_records`, `ledger_transactions`, `ledger_entries`, and `seller_id` model.

## Required implementation sequence

1. **Seller payable ledger**
   - Treat each seller-specific liability account as the authoritative seller payable balance.
   - Expose read-only seller statements through an owner-scoped RPC/view; sellers must never write ledger rows directly.
   - Keep platform commission revenue separate from seller payable.

2. **Refund request and execution**
   - Model a refund against a verified payment and order, with an explicit per-seller allocation for multi-seller orders.
   - Serialize cumulative refunds by locking the payment/order; reject amounts that exceed the remaining refundable amount.
   - For each seller, compute the cumulative target reduction to Seller NET from cumulative refunded gross and post only the delta not already recorded. Use integer minor units and deterministic rounding.
   - Post a balanced, idempotent reversing journal. Reduce the relevant seller payable and reverse the corresponding commission; credit payment clearing for the customer refund. Preserve a negative seller payable as a recoverable seller debt when a seller has already withdrawn.
   - Require approval by one finance admin and provider-execution confirmation by a different finance admin. Store provider reference, proof, actor, timestamps, and append-only audit events.
   - Do not mark a refund complete until the external provider result is independently confirmed.

3. **Payout reservation and maker-checker**
   - Add payout requests with a strict state machine and immutable event history.
   - Calculate available seller funds from the seller liability ledger, less outstanding reservations; reject requests above available positive balance.
   - Require one finance admin to approve and a different finance admin to confirm the external transfer with provider reference/proof.
   - On confirmed payout, post a balanced idempotent journal debiting seller payable and crediting payment clearing. Admins verify and record the transfer; they do not manually send money from the platform.
   - Lock the seller account/request during balance checks and transitions to prevent concurrent over-withdrawal.

4. **Negative balance recovery**
   - Keep refund-created seller debt in the same seller payable account as a debit balance.
   - Future verified order earnings credit that account and automatically offset the debit before funds become available for payout.
   - Block payouts while the seller's net available balance is zero or negative.

5. **Reconciliation**
   - Reconcile provider payment/refund/payout references to immutable ledger references.
   - Add exception reports for missing, duplicate, amount-mismatched, or unbalanced entries; no silent repair or deletion of posted journals.

## Release-gate tests to add

- Multi-seller partial refunds, multiple sequential partial refunds, final full refund, and cumulative rounding (only the delta is posted).
- Refund allocation across sellers using deterministic largest-remainder allocation.
- Refund after a seller has already withdrawn; future earnings offset the negative payable before another payout.
- Two-admin approval/completion separation for both refunds and payouts; same-admin attempts must fail.
- Concurrent payout requests for one seller cannot reserve or pay more than the available balance.
- Idempotent webhook/provider retries cannot duplicate refund, payout, or journal records.
- Every posted journal is balanced; browser roles cannot execute trusted posting functions or mutate ledger rows.
- Seller statement visibility is owner-scoped; finance/admin visibility is role-scoped.

## Safety boundary

This branch is isolated from `main`. No production or staging Supabase schema has been changed, no migration has been applied, and no PR has been merged or deployed. The refund implementation now uses forward-only migration `20261221100000_order_refund_lifecycle.sql`, built against the captured Main marketplace catalog and a disposable compatibility fixture. CI run `50829780788` passed all five jobs before the final version-only rebase; the re-versioned branch is undergoing a fresh CI run. No live rollout is authorized.
