# TakiyaHub refund accounting policy gate

Status: **SELLER NET ALLOCATION AND FUTURE-EARNING RECOVERY APPROVED; OTHER REFUND/PROVIDER RELEASE DECISIONS REMAIN OPEN.**

This is a policy record and release gate. It does not authorize live migrations, provider calls, money movement, or acceptance of customer funds.

## Owner-approved accounting rules

1. `orders.commission_paisa` is the seller's **NET payable** after Marketplace fees and other approved deductions. It is the seller's liability, not Marketplace revenue. No commission rate is implied by this rule.
2. For a partial refund, reverse Seller NET proportionally against the original captured gross:
   `seller_NET_reversal_target = floor(original_seller_NET * cumulative_completed_refunds / captured_gross)`.
3. For each refund, post only the incremental difference between the new cumulative target and prior Seller NET adjustments. Cap the cumulative reversal at the original Seller NET.
4. The non-Seller-NET portion of a refund reverses the original `marketplace_retained_clearing` balance. That residual remains a liability/clearing balance until its accounting classification is separately approved; do not call it revenue.
5. If a Seller has already withdrawn the affected earnings, the full Seller NET reversal becomes a debit balance (seller debt) in Seller Payable. Future Seller NET credits must first offset the entire outstanding debit balance. No further payout may be requested or settled until the debt is fully cleared.
6. The original payment and journal entries remain immutable. Refunds post new balanced, idempotent reversal journals.

### Example in integer BDT paisa

- Captured payment: 10,000 paisa.
- Seller NET payable: 1,000 paisa.
- Customer refund: 400 paisa.
- Seller NET reversal: 40 paisa.
- Retained-clearing reversal: 360 paisa.
- Combined refund effect: DR Seller Payable 40; DR Marketplace Retained Clearing 360; CR Cash Clearing 400.

If the 40 paisa Seller NET was already paid out, Seller Payable becomes 40 paisa debit. The next Seller NET credits offset that 40 paisa before any new payout is allowed.

## Remaining owner/business decisions

The owner-approved rules above do not settle the following separate matters. Do not infer them:

- Refund eligibility, request window, evidence and who may request/approve.
- Full/partial refund treatment of discounts, tax, shipping/service already delivered, provider fees and chargebacks.
- Multi-seller order allocation and any non-Seller components beyond the currently recorded retained-clearing residual.
- Digital product/service entitlement after full or partial refund, including previously downloaded content.
- Provider choice, contract, supported refund API/webhooks, settlement timing and all BDT costs.
- Legal/consumer/tax treatment and any seller notice/dispute/write-off process for persistent debt.

## Required technical invariants

- Refunds apply only to verified captured payments.
- Cumulative provider-confirmed refunds cannot exceed captured gross, including concurrent attempts.
- Provider references and webhook event IDs are unique and replay-safe.
- Refund execution is provider-confirmed, idempotent, audited, and maker-checker controlled.
- Every journal balances in integer paisa and references its original payment/refund.
- Seller NET reversal uses cumulative deltas, preventing rounding drift.
- Negative Seller Payable is carried forward; future NET credits offset it before a new payout request/settlement.
- No refund or payout can be marked completed/paid without distinct actor controls and evidence.
- Full/partial refund state and entitlement changes are explicit and tested.

## Implementation and release boundary

- Draft-only refund SQL implements the approved proportional Seller NET delta and retained-clearing treatment.
- Disposable PostgreSQL CI tests validate the refund delta, prior-payout debt recovery, future NET offset, payout blocking, maker-checker and concurrency paths.
- These tests do not prove the live Staging schema has received the draft.
- Live schema alignment, provider integration, refund webhooks, business/entitlement decisions, independent accounting/security review and browser tests remain release blockers.
- Do not accept live customer funds or enable payout settlement until all applicable release gates are evidenced.

## Static release-gate safeguard labels

- seller recovery after payout: any Seller NET reversal already withdrawn becomes a seller debt; future Seller NET credits repay the full debt before payout.
- cumulative provider-confirmed refunds: the sum of confirmed refunds must never exceed captured gross, including concurrent attempts.
- balanced reversing journal: each refund creates an idempotent, balanced reversal journal in integer paisa.
- entitlement: full/partial refund effects on digital product/service entitlement must be explicit before provider-connected release.
