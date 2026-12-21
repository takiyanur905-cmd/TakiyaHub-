# Refund accounting release blocker

Status: **OWNER RULE CONFIRMED — draft implementation only; not deployed**

## Confirmed Seller NET rule

Seller NET is the seller's payable after the marketplace's defined fees/commissions and other approved deductions. It is the seller's liability balance, not marketplace revenue.

The owner confirmed that a partial customer refund reverses Seller NET proportionally to the refund amount against the original captured payment:

`seller_NET_reversal_target = floor(original_seller_NET * cumulative_refunds / captured_gross)`

The incremental reversal for each refund is the new cumulative target less prior posted Seller NET adjustments, capped at the original Seller NET amount. This cumulative-delta method prevents rounding drift across multiple partial refunds.

Example:

- Captured payment: 10,000 paisa.
- Seller NET payable: 1,000 paisa.
- Customer refund: 400 paisa.
- Seller NET reversal: 40 paisa.
- Non-seller retained-clearing reversal: 360 paisa.

If the seller has already withdrawn the affected NET earnings, the Seller Payable account may become negative. Future Seller NET credits must offset that debit balance before another payout can be requested.

## Required balanced ledger treatment

The original payment recognition journal records:

- Debit `cash_clearing` for captured gross.
- Credit the seller's `seller_payable_<seller>` for Seller NET.
- Credit `marketplace_retained_clearing` for captured gross less Seller NET.

The draft refund treatment now reverses the same recognized components:

1. Customer refund journal: debit `marketplace_retained_clearing` for refund gross; credit `cash_clearing` for refund gross.
2. Seller NET adjustment journal: debit Seller Payable by the incremental Seller NET reversal; credit `marketplace_retained_clearing` by the same amount.

Across both journals, the net effect is:

- Debit Seller Payable by Seller NET reversal.
- Debit Marketplace Retained Clearing by refund gross less Seller NET reversal.
- Credit Cash Clearing by full refund gross.

For the 400-paisa example: debit Seller Payable 40; debit Marketplace Retained Clearing 360; credit Cash Clearing 400.

The retained-clearing residual remains a liability/clearing balance under the current payment-recognition contract. It must **not** be described as marketplace revenue unless a separate, approved accounting classification establishes that treatment. Taxes, shipping, discounts, chargebacks, and other components still require a separate mapping before any production accounting launch.

## Release tests required

1. Original payment journal exactly matches captured gross, Seller NET, and the approved retained component.
2. One partial refund produces the exact proportional Seller NET reversal and retained-clearing delta.
3. Multiple partial refunds use cumulative targets and post only incremental deltas; rounding equals the final cumulative target.
4. Full refund reverses the exact remaining recognized balances without duplicate or negative residual caused by rounding.
5. Refund completion is idempotent and concurrent completions cannot over-refund or duplicate journal entries.
6. Seller debt created after a prior payout is offset by future NET earnings before a new payout can be requested.
7. Every journal entry balances, every account balance has an explained classification, and the refund subledger reconciles to the general ledger.

## Current release boundary

- The owner has confirmed the proportional Seller NET refund rule.
- The corrected SQL and regression assertions remain draft-only until CI passes and the full ledger classification is independently reviewed.
- PR #4 must remain Draft/Open. Do not merge, deploy, or run live money movement during this review.
- No live database changes were made for this review.
