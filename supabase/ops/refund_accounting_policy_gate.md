# TakiyaHub refund accounting policy gate

Status: **BLOCKED — policy decisions required before a refund migration or posting RPC is safe.**

This document is a decision and review gate, not an implementation. It creates no refund records, changes no order/payment status, posts no ledger entries, and calls no payment provider. Do not accept live customer funds while this gate remains open.

## Why implementation is deliberately paused

The current payment journal credits each seller's payable account with the seller's gross share after commission, credits platform commission revenue, and debits payment clearing. Ledger history is append-only. A refund therefore requires a new balanced reversing journal; editing the original payment journal is prohibited.

A seller may already have received a payout before a refund arrives. The current schema has no approved seller receivable, negative-payable recovery, reserve/hold, or loss-allocation policy. Automatically debiting a seller payable that no longer has sufficient funds could create an invalid or misleading balance. Silently charging the marketplace for that shortfall would also be an unapproved commercial decision.

## Decisions required from the marketplace owner

Record each decision in a versioned policy before implementation:

1. **Refund authority and eligibility**
   - Who may request a refund: customer, admin/support, or both?
   - Which reasons and order states qualify?
   - Is there a time limit or evidence requirement?
   - Who approves, and is dual approval required above a threshold?

2. **Customer refund amount**
   - Full refund only, or partial refunds too?
   - How are discounts, taxes (if applicable), delivery/service already performed, and payment-provider refund fees treated?
   - Is the customer refunded only to the original payment method?

3. **Commission reversal**
   - Is platform commission fully reversed, proportionally reversed, or retained for defined reasons?
   - How are rounding remainders allocated across multi-seller order lines?
   - Who bears non-refundable provider fees and chargeback costs?

4. **Seller recovery when earnings remain unpaid**
   - Debit the seller's available payable first?
   - May the remaining amount be reserved against future seller earnings?
   - Is a seller receivable/repayment obligation permitted, and what consent, notice, dispute and legal review are required?
   - What happens if the seller account closes or future earnings never arise?

5. **Seller recovery after payout**
   - Seller receivable, future-earning hold, marketplace loss, or another explicitly approved treatment?
   - Define limits, aging, dispute handling and write-off authorization.
   - Do not infer permission to create a negative seller balance.

6. **Digital/service entitlement**
   - Full refund: revoke download/service access immediately, or retain access in specified cases?
   - Partial refund: does access remain, become limited, or require manual review?
   - Define how completed services and already-downloaded files are handled.

7. **Order and payment statuses**
   - Define the distinction between refund requested, submitted, provider-confirmed, failed, reversed and disputed.
   - Define whether a full refund changes the order to `refunded`; define partial-refund status without incorrectly marking an order fully refunded.
   - Define what happens to fulfilment while a refund is pending.

## Non-negotiable technical invariants

After the policy is approved, a separate migration and backend flow must enforce:

- Only a verified captured payment can be refunded.
- A refund request has a server-generated idempotency key and immutable audit trail.
- Cumulative provider-confirmed refunds cannot exceed the captured amount, even under concurrent requests.
- Provider refund IDs and webhook event IDs are unique and replay-safe.
- Provider signature, merchant identity, original payment reference, currency and exact amount are verified server-side.
- A refund is not successful until the provider confirms it; a request or browser redirect is not proof.
- Each successful refund posts exactly one balanced reversing journal, with references to the original payment and refund.
- Original payment and ledger rows remain immutable.
- The accounting allocation reconciles exactly to the refund amount in integer BDT poisha.
- Insufficient seller payable must follow the approved recovery policy; no silent negative balance or unexplained marketplace loss.
- Full and partial refunds have explicit entitlement and order-state behavior.
- Staging tests cover duplicate/concurrent requests, over-refund attempts, delayed/out-of-order webhooks, provider failure/reversal, multi-seller rounding, seller payout-before-refund, and seller closure.
- Daily reconciliation compares provider settlement/refund statements with payment records, refund records, orders and ledger journals.

## Implementation sequence after decisions

1. Version and approve the written policy.
2. Independently review the accounting design and seller recovery terms.
3. Add refund request/event tables with RLS and immutable audit history.
4. Add service-role-only provider-confirmation RPC with row locking and idempotency.
5. Add balanced reversal posting using the approved seller/commission/fee allocation.
6. Add Release Gate assertions and synthetic staging tests.
7. Connect a selected provider only after its fees, contract, webhook and refund capabilities are verified and explicitly approved.
8. Run concurrency, role-based, reconciliation and independent security tests before any live funds.

**Current status:** No refund migration, refund RPC, refund provider integration, or refund-ledger posting is implemented. This is intentional fail-closed behavior, not a completed refund feature.
