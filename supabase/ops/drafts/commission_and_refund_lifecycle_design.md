# Draft design — commission policy and refund lifecycle

**Status: requirements/design only. No rate selected, no executable migration, no provider integration, and no database change.**

## A. Commission policy

### Current gap
The current main-branch payment-posting RPC accepts `p_commission_minor` from a trusted service-role caller. It checks bounds and journal balance, but the 001–009 migration sequence does not store an owner-approved commission rate or derive the amount from a governed configuration.

### Required policy model
Create a versioned commission policy with:
- policy ID and version;
- rate in basis points (integer);
- currency (BDT only until another currency is explicitly supported);
- effective-from timestamp and optional effective-until timestamp;
- active flag;
- created_by and created_at;
- reason/change note;
- immutable change history.

Only a narrowly authorized owner/super-admin role may change the active rate through an audited RPC. Do not allow browser clients to write policy rows directly.

### Order/payment calculation contract
- The order should capture the policy version used for pricing, or the payment-posting function must select and lock the effective policy deterministically.
- Calculate commission from the verified order subtotal using integer minor units and a documented rounding rule.
- For multi-seller orders, allocate the total commission deterministically by seller gross; assign any rounding remainder to a deterministic final seller, and test that seller credits plus commission equal the payment amount.
- Store the applied rate, policy version, commission amount and currency on the payment/order ledger record so historic transactions do not change when the rate is later updated.
- Reject payment posting if there is no active approved policy, currency differs, amount mismatches, or calculated commission is outside the supported range.
- Never accept a commission amount supplied by an untrusted browser.
- The trusted backend must not invent or hardcode the rate.

### Owner decision required later
The platform owner must explicitly choose the rate and effective date after reviewing the commercial impact. Until then, leave commission configuration unset and do not accept real payments.

## B. Refund lifecycle

### Current gap
The main-branch migrations 001–009 do not implement refund tables or refund RPCs. The `refunded` order enum value is not a refund system. Do not copy Staging's refund schema blindly into the main schema.

### Proposed states
`requested → approved → completed`
and
`requested → rejected`
and
`requested → cancelled` (customer, only before review).

For partial refunds, allow multiple requests only while cumulative completed + approved/reserved amounts do not exceed the captured payment amount. If partial refunds are not needed initially, explicitly limit v1 to full refunds and simplify the state model.

### Proposed records
- Refund request: order/payment ID, customer ID, requested amount in BDT minor units, reason, status, created timestamp.
- Approval: approver ID, timestamp, decision, reason.
- Completion: separate settlement actor ID, timestamp, provider reference, evidence/proof reference, settled amount.
- Append-only refund event history: old/new status, actor, reason, provider reference, timestamp.
- Ledger journal reference linking the refund to the original payment and reversal/adjustment entries.

### Separation of duties
- The approver cannot complete the same refund.
- The completion actor must be an authorized finance/settlement user and different from the approver.
- Completion requires independently verified external provider settlement evidence.
- The database records a settlement that has already happened; it does not call a bank or MFS provider.
- The refund requester cannot approve or complete their own refund.

### Financial controls
- Lock the payment and order rows during approval/completion.
- Reserve approved refund amounts so concurrent requests cannot exceed refundable balance.
- Enforce cumulative refund ceiling against captured payment minus completed refunds and other active reservations.
- Require idempotency for provider references and completion requests.
- Post balanced, immutable journal entries exactly once.
- Reconcile original payment, commissions, seller payable, platform revenue, refund and any commission adjustment.
- Define whether digital file access is revoked after refund, partial refund, chargeback, seller suspension, or product removal. Enforce this in the entitlement endpoint, not only in the UI.

### Release tests
- Customer can request only their own eligible paid order.
- Unpaid/cancelled/already fully refunded orders cannot be refunded.
- Amount must be positive and within remaining refundable balance.
- Duplicate/concurrent requests cannot reserve more than the captured amount.
- Requester cannot review own request.
- Approver cannot complete the same refund.
- Non-finance user cannot approve/complete.
- Completion requires proof and unique provider reference.
- Duplicate completion cannot post a second journal.
- Ledger remains balanced and immutable.
- Download entitlement follows the approved refund/chargeback revocation policy.
- Full lifecycle must be tested with separate controlled JWT identities in an isolated validation environment.

## Non-goals and safety boundaries

- This design does not select a payment provider or payout provider.
- It does not configure bKash, Rocket, Nagad, bank transfer, cards, or gateways.
- It does not transfer or refund money.
- It does not select a commission percentage.
- It does not enable production orders, payments, refunds, digital delivery, or payouts.

**Next gate:** obtain explicit owner approval for the commission rate and refund business policy; then prepare a migration draft and tests for isolated staging only. No live database action is authorized by this document.

## Revision 2 — commission allocation arithmetic

The source migration's former “last seller receives all remainder” rule was found to be unsafe for small final seller shares. The main migration source now uses largest-remainder allocation: floor each pro-rata share, rank fractional remainders descending with seller UUID as deterministic tie-break, and distribute residual minor units one per highest-ranked seller. A per-seller guard rejects allocations below zero or above that seller's gross.

The CI checker tests exact conservation and per-seller caps over exhaustive small integer vectors and targeted edge cases. This is a model/source-contract test only; PostgreSQL parsing, transaction behavior, and runtime tests remain required.

This does **not** set the commission rate. The trusted caller still supplies a commission amount, and payment posting remains blocked until an owner-approved versioned policy and trusted webhook verification are implemented.
