# Refund release boundary — 2026-12-20

**Status: refunds are not implemented or enabled.**

## Source findings

- The admin UI explicitly tells operators that refunds are not yet enabled.
- The frontend does not call a refund RPC or expose a refund action.
- The active main migration inventory includes a `refunded` order status value, but does not implement a complete refund lifecycle. A status value is not proof that money was reversed or that a buyer was refunded.
- Do not mark an order refunded merely by changing its status. No payment-provider refund call, reversal journal, or buyer notification is wired.

## Owner decisions required before implementation

1. Whether partial refunds are allowed, and how line items, delivery fees, discounts, and taxes are apportioned.
2. Who may request, approve, and execute a refund; requester and approver/settler must be separate actors.
3. Whether a refund requires a verified provider refund reference and proof.
4. Whether digital-product access is revoked after a full or partial refund, and the policy for already-downloaded files.
5. How seller payable, commission, platform revenue, and ledger entries are reversed without editing historical entries.
6. How duplicate requests, provider retries, partial failures, and concurrent refunds are made idempotent.

## Release tests required

- Exact full/partial refund arithmetic and balanced reversal entries.
- Cross-user authorization and role checks.
- Distinct requester/approver/settler identities.
- Idempotency and concurrent requests.
- Entitlement revocation behavior.
- Verified provider result and reconciliation.
- Buyer/seller audit trail and notification behavior.

## CI protection

`scripts/check-refund-release-guard.js` asserts that no refund action is exposed until a separately reviewed lifecycle exists. This is a fail-closed source guard, not a refund test.
