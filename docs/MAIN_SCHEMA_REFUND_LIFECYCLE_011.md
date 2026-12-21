# Main-schema Refund Lifecycle — Migration 011

## Scope
This is the canonical Main-schema refund implementation for migrations 001–010. It is separate from the Staging schema and does not reuse Staging refund tables or RPCs.

## Lifecycle
- A customer requests a full or partial refund for their own paid/processing/completed order.
- The order and verified BDT payment are locked while the request is created.
- Requested, approved and settled amounts are reserved against the captured payment; cumulative reservations cannot exceed the payment.
- An active admin other than the requester approves or rejects the request.
- A trusted service-role backend records settlement only after the provider has independently confirmed the exact refund. It must provide a second active finance admin as settlement confirmer, different from the approver and requester.
- Provider refund references are unique. Replays of the same completed refund are idempotent; a different reference cannot settle the same request twice.
- Refund allocations are computed from every positive credit component in the original payment journal using cumulative largest-remainder arithmetic. This includes seller payable and any retained-liability/commission components; no credited portion of the captured payment is silently omitted. Only the incremental delta is posted for each partial refund, and all component deltas sum exactly to the refund amount.
- The journal debits every original payment credit component and credits payment clearing. Original journals remain immutable. A full cumulative refund also changes the order status to `refunded`, invoking the existing immutable order-status audit trigger; partial refunds retain the order's current fulfillment status while payment status becomes `partially_refunded`.
- If the seller has already been paid, the seller payable may become negative; future sales credit the same liability account and first offset that debt.
- Refund settlement locks seller payable accounts and refuses to consume funds reserved by a still-open seller payout. The unpaid payout must be resolved first.

## Access and audit
- Refund request/event rows are readable only by the buyer and admins.
- Refund allocation and event writes are not exposed to browser roles.
- Refund events and financial allocations are append-only.
- Customer cancellation is available only while the request is still unreviewed.
- Trusted settlement RPC checks the JWT role claim for `service_role` and is service-role only; never expose service-role credentials in browser code.

## Explicit boundaries
- The migration does not call a bank, MFS, or payment provider. Provider integration, signature verification, merchant identity checks, webhook ingestion, retry policy and reconciliation remain backend/provider work and are not activated by this migration.
- The current download-entitlement predicate accepts only payment status `verified`. A partial refund changes the payment status to `partially_refunded`, so digital download access is conservatively revoked after any partial refund as well as a full refund. This is fail-closed behavior pending an explicit product policy decision; do not change it implicitly.
- Commission is reversed proportionally from the commission amount already recorded on the original payment journal. No commission percentage or new rate is selected here.
- No live database, merge, deployment or external transfer was performed.

## Release verification
The branch CI applies migrations 001–011 to disposable PostgreSQL, checks RLS/ACLs and immutable audit controls, runs a multi-seller sequence of partial then full refunds, exercises refund-after-payout seller debt, checks idempotency and balanced journals, and races two trusted settlement workers against one refund.
