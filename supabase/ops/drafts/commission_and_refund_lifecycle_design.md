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


## Revision 3 — commission policy governance and immutable order snapshot

This revision makes the future implementation contract explicit without selecting a percentage or creating an executable migration.

### Proposed data contract

A future `commission_policy_versions` record should contain:
- `id` UUID primary key and monotonically increasing `version_number`;
- `currency='BDT'`;
- `rate_bps` integer constrained to 0–10000 (basis points; 10000 = 100%, not a recommended rate);
- `effective_from` and optional `effective_until`, with a non-empty interval;
- `status` limited to `draft`, `approved`, `superseded`, or `withdrawn`;
- `created_by/created_at`, `approved_by/approved_at`, and a required change reason;
- no UPDATE/DELETE permission for browser roles; corrections should create a new version, not rewrite an approved historical version.

An approved version must have a distinct authorized approver, a complete actor/time pair, and no overlapping approved effective interval for the same currency. The active policy lookup must return exactly one approved version for the payment's authoritative verification timestamp; zero or multiple matches must fail closed.

### Approval and rate-change control

- Rate remains unset until the owner explicitly chooses it and the effective date.
- A proposed rate is a draft and cannot be used for payment posting.
- The owner-authorized approver activates a version through a narrow audited database function; direct table writes are revoked.
- A policy change affects only payments verified at or after its effective timestamp. It never recalculates historical paid orders.
- No browser-supplied rate, commission amount, policy ID, or effective timestamp is trusted.
- The trusted backend verifies the payment-provider webhook and passes only provider evidence/identity; the database selects the policy from the server-recorded verification timestamp.

### Exact arithmetic contract

For eligible commission base `B` in BDT minor units and integer rate `R` basis points, compute the total commission using integer arithmetic and a documented rounding mode, proposed as half-up:
`commission_minor = floor((B * R + 5000) / 10000)`.
Use numeric/integer-safe arithmetic to avoid bigint multiplication overflow. Require `0 <= commission_minor <= B`.

For multi-seller orders, allocate this already-calculated total using the largest-remainder algorithm in Revision 2. Persist the policy version, rate basis points, commission base, total commission, currency, and each seller allocation with the payment/ledger record. Reconciliation must prove:
`sum(seller_net_minor) + commission_minor = captured_amount_minor`.
If platform fees, taxes, discounts, or provider fees are later introduced, define whether they enter the commission base before enabling them; do not silently alter this formula.

### Required tests before payment activation

- no approved policy -> reject;
- future-dated policy -> not selected early;
- expired/superseded policy -> not selected;
- exactly one policy at a boundary timestamp -> selected deterministically;
- overlapping approved intervals -> database rejects activation;
- browser cannot insert/update/delete or invoke approval;
- unauthorized staff cannot approve;
- approver cannot approve own proposal if maker-checker is required;
- historical order keeps original version after later rate changes;
- rate 0 and 10000 boundary behavior;
- rounding boundaries around half minor units;
- multiplication overflow guard;
- single-seller and multi-seller allocation conservation;
- duplicate webhook/idempotency cannot post a second payment or journal.

## Revision 4 — refund v1 decision framework (no business choice assumed)

The first refund release should default to **disabled** until the owner selects one of these scopes. No choice is inferred here.

- **Full-refund-only v1:** simpler reservation and reconciliation; one request may reserve the full remaining captured amount. Partial refunds are rejected.
- **Partial-refund v1:** requires cumulative reservations, remaining-balance calculations, and explicit rules for line-item allocation and digital entitlement.

Before either scope is activated, the owner must decide:
1. eligibility window and eligible order/payment states;
2. whether a downloaded digital product remains accessible after full or partial refund;
3. who bears non-refundable provider fees;
4. whether seller commission is reversed fully or proportionally;
5. whether the customer can cancel a request before approval;
6. acceptable proof and unique provider reference for completed external refunds.

### Refund accounting invariant

A refund completion must reference the original verified payment and create exactly one balanced reversal/adjustment journal for the completed amount. The refund amount must never exceed captured amount minus completed refunds minus active approved reservations. Seller payable, platform commission, and any provider-fee treatment must be derived from the original payment allocation snapshot, not recalculated using today's commission rate.

A refund record must preserve requester, approver, and settlement actor separately. The requester cannot approve or settle; the approver cannot settle. Event history is append-only. Completion records an already completed external refund and does not itself transfer money.

### Digital entitlement invariant

The download authorization decision must re-check current order/payment state, product publication/eligibility, seller active state, and refund/chargeback revocation policy at the moment access is granted. A previously issued short-lived signed URL may remain usable until expiry; use short expiry and avoid issuing a new URL after revocation. The Storage policy and any server-side delivery endpoint must enforce the same rule.
