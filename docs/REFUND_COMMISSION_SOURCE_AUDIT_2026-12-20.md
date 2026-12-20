# Refund and commission source audit — 2026-12-20

**Status: read-only source review. No database, deployment, payment, refund, or payout action was performed.**

## Verified canonical source facts

### Payment and commission
- `20261220000100_core_marketplace.sql` defines BDT order totals in integer minor units and the ledger foundation.
- `20261220000300_orders_delivery_ledger.sql` defines `payment_records` and the trusted-backend-only `record_verified_order_payment(..., p_commission_minor, ...)` RPC.
- The payment RPC requires the `service_role` JWT, locks the order, checks the verified amount against the order total, allocates seller payable and commission ledger entries, and checks that the journal balances.
- The RPC accepts the commission amount from its trusted caller. The main migration sequence has no versioned commission-policy table, no approved rate, and no database-side rate calculation.
- Therefore a correct ledger balance does not prove the commission amount is commercially authorized. Do not enable payment posting until the owner-approved rate, effective date, rounding, multi-seller allocation and change-control rules exist and are tested.
- Do not place a service-role key in the browser or accept a commission amount from a browser client.

### Refunds
- `20261220000100_core_marketplace.sql` includes `refunded` in the order status enum and seeds a customer refund payable ledger account.
- The main migrations 001–009 do not create a refund-request table, refund event history, refund approval/completion RPCs, or a refund settlement journal workflow.
- An order status value and an unused ledger account are not a refund feature. Changing an order to `refunded` alone would not return money, reconcile seller payable/commission, preserve settlement evidence, or prevent duplicate refunds.
- `payment_records.status` includes `refunded` and `partially_refunded`, but there is no main-schema refund lifecycle that safely drives those values.
- Do not copy the Staging refund model into Main: the two schema generations have different table names, units, roles and RPC contracts.

### Payout separation-of-duties
- `20261220000900_seller_payout_requests.sql` currently allows the same admin RPC actor to approve and later mark the same payout paid.
- The separate maker-checker SQL is still a draft. It must be reviewed against the exact migration and validated in an isolated PostgreSQL database before application.
- The database only records an externally completed transfer; it does not initiate bank or mobile-financial-service transfers.

## Safe implementation order

1. Keep all payment, refund and payout execution disabled.
2. Approve one canonical database generation and reconcile the frontend contract.
3. Add a versioned commission policy with explicit owner authorization and deterministic integer rounding; test single-seller and multi-seller orders.
4. Decide refund v1 scope: full-only or partial; decide digital-download revocation on refund; define eligible order states, time limits, customer communication and settlement evidence.
5. Define separate refund requester, approver and settlement actor permissions. The same actor must not request/approve/settle their own refund; approver and settlement actor must differ.
6. Add idempotent, row-locked refund reservations and append-only events; reconcile balanced reversal/adjustment journals against the original payment, commission and seller payable.
7. Validate all flows with separate controlled identities and concurrency tests in an isolated database.
8. Only after passing the release gate and receiving explicit activation approval should a payment provider or payout/refund provider be considered.

## Decisions that cannot safely be guessed

- Marketplace commission percentage and effective date.
- Whether the first release supports full refunds only or partial refunds.
- Refund eligibility window and treatment of already downloaded digital files.
- Whether fees charged by a payment provider are refundable and who bears them.
- Which distinct staff roles can approve and settle refunds/payouts.
- Which payment/refund provider and settlement evidence are accepted.

## Explicit non-actions

No rate was invented. No provider was selected. No refund was issued. No seller was paid. No live schema was modified. No production secrets or credentials were requested.

## Revision 2 — multi-seller rounding defect found and corrected in source

A further arithmetic review of `record_verified_order_payment` found that the earlier allocation gave every seller a floored pro-rata share, then assigned **all** remaining minor units to the last seller ordered by UUID. That is unsafe: with gross amounts 100, 100, and 1 and a test commission of 50 minor units, the old algorithm assigned 2 commission units to the 1-unit seller. The resulting seller net could not be represented as a non-negative payable and the journal would fail its balance check.

The unexecuted main migration source was revised to use deterministic largest-remainder allocation:
1. Calculate each seller's integer floor share.
2. Rank fractional remainders descending, with seller UUID as a deterministic tie-break.
3. Distribute the remaining minor units one each to the highest-ranked sellers.
4. Reject any allocation outside zero through that seller's gross.

A new CI property/source checker exhaustively tests small positive seller-gross combinations (up to four sellers, each gross 1–5 minor units) across every commission amount from zero through total gross, plus targeted edge cases. It verifies exact commission conservation and that no seller's commission exceeds gross. This is a JavaScript model/source-contract test, **not PostgreSQL execution**.

The owner-approved commission rate remains unset. This correction does not authorize payment activation, and no provider or rate has been selected. Refund lifecycle remains unimplemented in main migrations 001–009.


## Revision 3 — release implementation contract cross-check

The companion design `supabase/ops/drafts/commission_and_refund_lifecycle_design.md` now specifies the missing policy governance and refund decisions in greater detail.

### Commission policy controls to implement later
- Immutable, versioned policy records with BDT currency, integer basis-point rate, effective interval, approval actor/time, and mandatory change reason.
- Exactly one approved policy must match the payment verification timestamp; no policy or overlapping policies means fail closed.
- Rate remains deliberately unset. A draft or unapproved rate must never reach payment posting.
- Proposed integer half-up calculation is documented as a design candidate, not yet adopted as an owner-approved commercial policy.
- Payment and ledger records must snapshot the policy version, rate, commission base, and resulting allocations. Later rate changes cannot rewrite historic orders.
- The trusted server must verify provider webhook authenticity. Browser input cannot supply the rate, commission amount, policy ID, or trusted verification timestamp.

### Refund implementation controls to decide
- The owner must select full-refund-only or partial-refund v1. Neither is assumed.
- Refund reservations must be row-locked and cumulative; concurrent approved reservations plus completed refunds cannot exceed captured payment.
- Refund completion must use the original payment's saved commission/seller allocation snapshot, create one balanced immutable reversal/adjustment journal, and require a unique provider reference plus evidence.
- Requester, approver, and settlement actor are separate recorded identities; requester cannot approve/settle and approver cannot settle.
- Digital entitlement and Storage access must share the same current-state revocation rules.

### Validation boundary
These are source/design requirements only. No SQL migration was added or applied, no PostgreSQL parser/runtime was run, no provider webhook was verified, no refund/payout/payment was executed, and no rate or refund policy was selected. The primary and staging schemas remain incompatible with the main frontend contract; this design work does not resolve that canonical-schema blocker.
