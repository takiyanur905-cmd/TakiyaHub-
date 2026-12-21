# TakiyaHub refund security review

**Status:** Draft code review completed; latest Draft CI passed on commit 1e2dbeaff3d84257dbccd06f708e9c096b56d1f2 (workflow run 50752433343, all checks successful). The full code-level PostgreSQL Refund/Payout release suite previously passed on e2602a26; commits after that were documentation-only. This is not an external penetration test or production approval.

## Controls reviewed

- Refund tables enable RLS. Browser roles have read-only table grants; anonymous users cannot read them, and authenticated users cannot directly insert, update, delete, or truncate refund records.
- Customer read policies scope requests, lines, and events to the owning customer; admin read policies use the active-admin predicate.
- Public refund RPCs use `SECURITY DEFINER` with an empty fixed `search_path`, fully qualified object names, explicit `auth.uid()` / active customer or active-admin checks, and grants to `authenticated` only. `anon` and `PUBLIC` execution is revoked.
- Trigger-only helpers validate that each refund line belongs to the request's order and original seller, and prevent refund-event update/delete.
- Customer request idempotency is serialized by an advisory transaction lock; order/payment/refund/ledger locks are taken in a documented order.
- Provider refund references have a normalized unique index. Completion requires external reference and proof, checks cumulative refund limits, and posts a balanced journal exactly once.
- Refund settlement uses two-person maker-checker: the approving administrator cannot record settlement. The table constraint also requires distinct `reviewed_by` and `completed_by`.
- Refund/payout races lock the same seller payable account; a refund after a completed payout may create a negative seller payable which is recovered from future earnings.

## Policy baseline

- Partial monetary refunds below a digital order-item's full line value retain that line's file entitlement. A fully refunded line loses access.
- A quantity greater than one remains all-or-none at order-item level. Partial-quantity refund/download rights are unsupported.
- External refunds are manual: an administrator records a provider-confirmed refund with evidence. No automatic provider API is assumed.
- Refunds are not enabled in the frontend until the database Release Gate and browser checks pass.

## Release evidence

The Draft CI workflow passed canonical migrations, refund schema/RPC compilation, RLS/grant assertions, payout lifecycle tests, verified-payment ledger tests, digital entitlement tests, request/idempotency/cancellation/failure tests, refund completion and provider-reference races, seller-debt recovery, refund/payout locking, commission-delta regressions, and concurrent settlement checks on disposable PostgreSQL. The CI result is not a browser test or production deployment.

## Remaining launch blockers

1. Apply the reviewed additive schema/RPC drafts only to an explicitly approved isolated staging target; no live database changes have been made.
2. Run browser tests using isolated customer and two active admin accounts, including registration/login/password recovery, request, cancellation, approval, provider processing, two-admin completion, history, accounting visibility and permissions.
3. Perform independent human review / penetration testing before real payment or refund activation.
4. Keep payment, payout settlement, digital file transfer, and refund UI feature flags disabled until their respective release gates and live provider setup are approved.
