# Staging payment, seller payable, refund and payout continuity — 2026-12-21

## Live Staging evidence (read-only)

The live Staging `admin_review_payment` function:
- validates the payment and order, marks both approved/paid, and inserts an approved `commissions` row;
- does not create a seller-specific liability account or post a seller-earning journal.

The live `request_seller_payout` and `seller_commission_statement` functions treat approved `commissions.amount_paisa` as seller earnings, subtract commission adjustments, and subtract payout reservations/paid payouts. This confirms that the commission amount is the value the seller payout path considers payable.

The live `admin_complete_refund` path previously calculated cumulative commission reversal as a cumulative amount for each refund, causing duplicate over-reversal on multiple partial refunds. The Staging draft already corrects this by posting only the delta between the new cumulative target and prior adjustments.

## Draft-only changes in this PR

1. Payment approval creates/validates a deterministic seller liability account:
   `seller-payable:<seller UUID>`.
2. On an approved payment, the function creates/validates the commission row and posts one balanced, idempotent journal:
   - debit `seller_commission_reversal` expense for the seller earning;
   - credit the seller-specific payable liability for the same amount.
3. Payout completion locks the same seller liability account, reads credit-minus-debit balance, and rejects any settlement larger than the available balance.
4. Partial-refund commission reversal locks the same seller payable account, checks sufficient unreserved balance, debits the seller liability by the incremental commission reversal, and credits the commission expense account. It also protects amounts reserved by open payout requests. The payment-row lock serializes refunds for one payment; the seller-account lock serializes refunds against payouts.
5. The disposable PostgreSQL test fixture covers two partial refunds, insufficient payout, duplicate payout, concurrent settlement, payment amount mismatch, and seller earnings exceeding the order total.

## Important release blockers

- The live Staging `admin_review_refund` function currently changes refund status and records approval, but does not create the customer refund liability journal that `admin_complete_refund` later debits. The refund runtime fixture seeds an already-approved refund liability to test completion in isolation. That fixture seed is **not** proof that the live approval workflow creates the liability.
- If a seller has already been paid before a refund is completed, the seller payable may be insufficient. The draft fails closed rather than inventing a negative seller balance or silently charging the platform. The owner must decide the recovery policy (seller clawback/receivable, future-earnings offset, or platform-funded loss) before enabling refunds.
- No payment provider, refund API, payout API, webhook, or actual transfer is configured by this work.
- The existing Staging live schema remains incompatible with GitHub main in other areas; these drafts are Staging-shaped only.

## Safety boundary

All SQL changes in this PR are drafts applied only by GitHub Actions to a disposable PostgreSQL fixture. No live Supabase DDL/DML, real payment, refund, seller payout, paid service, or external authorization was performed. Keep payout and digital delivery release flags disabled; keep refunds unavailable until the blockers above are resolved.
