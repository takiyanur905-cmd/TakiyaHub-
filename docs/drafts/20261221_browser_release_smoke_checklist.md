# TakiyaHub browser release smoke checklist

**Status:** Prepared, not executed. Requires an approved isolated staging deployment and test accounts. Do not use production customers, real payment credentials, or real money.

## Required test identities

- Customer A: active customer with one verified BDT test order.
- Customer B: separate active customer with a different test order.
- Admin A: active administrator who reviews/approves.
- Admin B: a second active administrator who records externally simulated settlement.
- Seller A: active seller with accrued test payable and an approved payout request.

Do not place passwords, OTPs, provider secrets, or service-role keys in this checklist or repository.

## Customer browser flow

1. Register a new customer account without manual approval.
2. Sign out, sign in, request password recovery, and complete a password reset.
3. Open order history and confirm only the signed-in customer's orders and refunds are visible.
4. For a seeded verified BDT order, submit a refund for one order line with a reason.
5. Refresh/retry the exact submission; confirm the same request is returned and no duplicate request is created.
6. Reuse the idempotency key with a changed amount; confirm the server rejects it.
7. Cancel a requested refund and confirm the history changes to cancelled.
8. Confirm a customer cannot cancel another customer's refund or cancel an approved / processing refund.
9. Confirm the digital-file policy notice is visible before the Refund feature is enabled.

## Two-admin Refund flow

1. Sign in as Admin A; confirm the pending refund appears in the admin queue.
2. Reject one test request with a reason; verify the event history and released reservation.
3. Approve a different request; mark it processing.
4. Attempt completion as Admin A; expect rejection because the approver cannot settle their own refund.
5. As Admin B, enter a unique simulated provider reference and proof note; complete the refund.
6. Replay the exact completion; verify no second ledger journal.
7. Try a different request with the same provider reference; expect rejection.
8. Mark a separate processing request failed with a reason; confirm no ledger or payment-status change.
9. Confirm Admin B cannot access customer-only controls and Customer A cannot see Customer B's refund.

## Accounting and entitlement checks

1. Verify refund completion posts one balanced journal using recorded orders.commission_minor; do not configure an invented commission rate.
2. Verify partial refund commission deltas and Largest Remainder allocations reconcile exactly.
3. Verify seller payable becomes negative only when a completed refund follows a payout; future seller earnings offset that debt before another payout.
4. Verify a fully refunded digital order-item loses file access; a separate unrefunded line remains accessible.
5. Verify all file downloads remain disabled until the separate file-delivery release gate is approved.
6. Verify a payout approval cannot be settled by the same administrator and no browser-side direct ledger mutation is possible.

## Evidence to capture

- Browser, device, deployment commit SHA, and staging project identifier.
- Test account role labels only (never email addresses or credentials).
- Request IDs, status transitions, provider-reference test tokens, ledger transaction IDs, and pass/fail results.
- Screenshots with personal information and secrets redacted.

## Stop conditions

Stop immediately if a customer can see another customer's order/refund, if direct table writes succeed, if the same administrator can approve and settle, if any duplicate journal appears, if a provider reference is reused, or if a file remains accessible after its line is fully refunded.

No live migration, production deployment, real payment, or real refund is part of this checklist.
