# Refund accounting release blocker

Status: **OPEN — no production or Staging change authorized**

This note records the accounting defect found in the Draft refund-completion RPC. It is intentionally a decision record, not an implementation approval.

## Verified current posting

The original customer-payment journal recognizes:

- Debit `cash_clearing` for captured gross.
- Credit the seller's `seller_payable_<seller>` for the order's recorded Seller NET payable.
- Credit `marketplace_retained_clearing` for gross less Seller NET payable.

The refund-completion draft currently posts:

1. Debit `refunds_payable` for the full customer refund; credit `cash_clearing` for the same gross.
2. For a positive Seller NET reversal, debit Seller Payable and credit `refunds_payable` for the reversal.

The original payment journal does not credit `refunds_payable`. Consequently, the refund liability account retains a debit balance equal to refund gross less the Seller NET reversal. The journal entries balance individually, but the refund liability does not reconcile to the original payment recognition.

## Example using the draft's current proportional calculation

- Captured payment: 10,000 paisa.
- Seller NET payable: 1,000 paisa.
- Cumulative customer refund: 4,000 paisa.
- Proportional Seller NET reversal target: 400 paisa.
- Remaining refund amount: 3,600 paisa.

Current draft postings leave `refunds_payable` with a 3,600-paisa debit balance. This is not a validly explained liability balance under the original payment split.

## Candidate accounting treatment — requires explicit owner approval

If partial refunds are allocated proportionally to Seller NET, the balanced reversal would be:

- Debit Seller Payable by the incremental Seller NET reversal.
- Debit Marketplace Retained Clearing by refund gross less that incremental Seller NET reversal.
- Credit Cash Clearing by full refund gross.

For the example above: Debit Seller Payable 400; Debit Marketplace Retained Clearing 3,600; Credit Cash Clearing 4,000.

This is a **candidate only**. The proportional allocation rule and the classification of the retained amount have not been approved. Do not implement or deploy this treatment without explicit approval and a review of tax, shipping, discounts, affiliate commissions, chargebacks, and any other components that may affect the allocation.

## Required release tests after the accounting rule is approved

1. Original payment journal exactly matches captured gross, Seller NET, and the approved retained component.
2. One partial refund produces the exact approved allocation and leaves no unexplained refund-liability balance.
3. Multiple partial refunds use cumulative targets and post only the incremental delta; rounding across partial refunds equals the final cumulative target.
4. Full refund reverses the exact remaining recognized balances, with no duplicate or negative residual caused by rounding.
5. Refund completion is idempotent and concurrent completions cannot over-refund or duplicate journal entries.
6. Seller debt created after a prior payout is offset by future NET earnings before a new payout can be requested.
7. Every journal entry balances, every account balance has an explained classification, and the refund subledger reconciles to the general ledger.

## Current release boundary

- CI Run 692 passed all six jobs on the Draft branch.
- CI success validates the current test fixtures and migration contracts; it does not resolve this accounting classification issue.
- PR #4 must remain Draft/Open. Do not merge, deploy, or run live money movement while this blocker is open.
- No live database changes were made for this review.
