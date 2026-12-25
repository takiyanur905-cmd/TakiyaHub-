# Service Marketplace commission preview — release checklist

## Current state
- Service listings are existing Marketplace products with `delivery_type='service'`.
- Existing `create_order` creates unpaid drafts only. The service catalogue's order button remains disabled.
- The service commission policy defaults to 0 basis points, preview disabled, and collection structurally false.
- Admin may configure a proposed rate and enable a preview. The preview applies only to service line items; digital-product lines are excluded.
- The preview is informational only. It does not change `orders`, `payment_records`, `ledger_transactions`, seller payable balances, or payout eligibility.
- `SERVICE_ORDER_REQUEST_ENABLED`, `SERVICE_PAYMENT_ENABLED`, and `SERVICE_COMMISSION_COLLECTION_ENABLED` remain false.
- The existing zero-commission Seller NET payment RPC is not modified.

## Before charging service commission
1. Obtain explicit owner approval for the rate, rounding, currency, whether the fee is charged to buyer or seller, and how mixed service/digital orders are handled.
2. Extend the trusted payment capture flow so commission is calculated from the immutable service order-item snapshots and seller net is allocated per seller without changing digital-product economics.
3. Add a per-order-item commission allocation ledger and reconcile it to the general ledger; never treat Seller NET or retained liability as Marketplace income without a reviewed accounting entry.
4. Update the exact-item refund lifecycle so a settled refund reverses only the refunded service line's commission and seller-net allocation. Preserve other order items and their entitlements.
5. Prevent payout requests from exceeding reconciled seller net after service commission and refunds.
6. Implement provider-specific signed webhook verification, idempotency, amount/currency matching, settlement reconciliation and sandbox tests.
7. Run multi-seller, mixed-delivery, concurrent payment, partial refund and payout regression tests on a disposable PostgreSQL database and isolated provider sandbox.
8. Complete independent security/accounting review and obtain separate approval before enabling any order/payment/collection flag or deploying.

## Release boundary
This migration adds an Admin-controlled preview only. It intentionally does not replace `record_verified_order_payment`, post ledger entries, collect commission, create payment records, or enable service orders. Do not describe a preview as collected revenue.
