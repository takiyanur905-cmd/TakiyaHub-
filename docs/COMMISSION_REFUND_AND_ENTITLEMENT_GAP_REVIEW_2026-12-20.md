# Commission, refund, and digital entitlement source review — 2026-12-20

**Status: read-only source review and design proposal only. No database changes, deployments, payments, refunds, or payouts were performed.**

## 1. Source files inspected

- `supabase/migrations/20261220000100_core_marketplace.sql`
- `supabase/migrations/20261220000300_orders_delivery_ledger.sql`
- `supabase/migrations/20261220000400_admin_order_operations.sql`
- `supabase/migrations/20261220000900_seller_payout_requests.sql`
- Current `app.js`
- Existing refund/commission and digital-delivery audit notes.

## 2. Confirmed order and cancellation behavior

- `create_order(p_items)` accepts only authenticated active customer accounts and published products; product prices, seller IDs, and totals are derived from database rows, not browser-submitted prices.
- It creates only `pending_payment` orders. The UI explicitly tells the customer that payment is not active and that the order is not confirmed.
- `cancel_unpaid_order(p_order_id)` only changes the authenticated customer's own `pending_payment` order to `cancelled`.
- The order status event trigger records status changes, with the optional note supplied through a transaction-local setting.
- `admin_advance_order` permits only `paid → processing/completed` and `processing → completed`. It does not permit arbitrary status changes.
- The paid-order payment RPC locks the order and rejects payment posting unless the order is still `pending_payment`. This blocks a late payment posting after an unpaid order was cancelled.
- No refund RPC or refund settlement path exists in main migrations 001–009. Paid orders must not be “cancelled” by reusing the unpaid cancellation function; a refund workflow is a separate missing feature.

## 3. Commission policy gap

The payment posting RPC accepts `p_commission_minor` from its trusted service-role caller. It validates that the amount is non-negative and does not exceed the order total, then allocates the commission among sellers using deterministic largest-remainder arithmetic. It does **not** calculate the commission from an approved policy.

### Required versioned policy model (design only)

A future policy should be immutable after approval and include:

- Stable policy ID and monotonically increasing version.
- State: draft, approved, active, superseded, or retired.
- Effective-from and optional effective-until timestamps, with no overlapping active periods for the same marketplace scope.
- Currency (initially BDT only unless separately approved).
- Rate representation as integer basis points or an exact rational representation; no floating-point arithmetic.
- Explicit calculation base: product line gross, discounts, tax, shipping, refunds, and coupon allocation must each be explicitly included or excluded.
- Rounding method: integer minor units with the existing largest-remainder allocation and deterministic seller tie-break.
- Scope: marketplace-wide or a specifically approved seller/category scope.
- Created-by, approved-by, approved-at, change reason, and immutable audit history.
- A per-order snapshot of policy ID/version, calculation base, rate, total commission, and per-seller allocations. Later policy changes must never rewrite historical orders.
- A database-side calculation or trusted backend that selects the effective approved policy and independently verifies the supplied calculated amount. Browser input must never select a rate or commission amount.

No percentage, rate, calculation base, or effective date is selected in this proposal. Owner approval is required before any active policy exists.

## 4. Refund lifecycle gap and proposed control model

The `refunded` order enum value and `payment_records.status` values do not implement a refund process. A complete flow needs a separate refund case, append-only events, idempotent settlement, and reversing/adjusting journal entries.

### Proposed states (not implemented)

`requested → under_review → approved → settling → settled`

Alternative terminal states: `rejected`, `cancelled`, and `failed`. A failed provider attempt must remain retryable using the same idempotency identity, not create a second refund.

### Minimum data and safeguards

- Refund case ID, order ID, original verified payment ID, customer ID, requested amount, approved amount, currency, reason, and full/partial indicator.
- Provider refund reference and idempotency key with unique constraints.
- Separate requester, approver, and settlement confirmer identities; requester cannot approve their own request, and approver cannot be the settlement confirmer.
- Row locks around the original payment/order and refund case; aggregate checks so total settled plus reserved refunds never exceed the verified payment amount.
- Full and partial refund rules, minimum/maximum amount, refund window, provider fees, and treatment of multiple sellers must be approved before implementation.
- Balanced reversal/adjustment journal entries tied to the original payment and original commission-policy snapshot. Never edit or delete the original ledger entries.
- Seller payable reversal must be limited to the amount still payable. If seller earnings have already been paid, define a separate recoverable balance/debt process rather than silently driving payable negative.
- Append-only state events, actor/time/reason, provider response reference, and reconciliation report.
- A refund must not be marked settled merely because an admin clicked a button; it requires independently verified provider settlement evidence.

## 5. Digital file entitlement findings

### Existing controls

- The bucket `takiya-product-files` is configured private with a 50 MiB object limit.
- Storage object paths are expected to begin with the product UUID folder.
- Seller upload/update/delete policies require an active seller owning an eligible draft, pending-review, or rejected digital-file product.
- Buyer object reads and `get_entitled_product_file(p_product_id)` currently rely on an order belonging to the authenticated user with status `paid`, `processing`, or `completed`.
- The browser creates a 60-second signed URL after the entitlement RPC returns the object path.

### Gaps / policy decisions

1. The entitlement query does not currently join and verify that the product remains published or that the seller account remains active. Whether delisting or seller suspension revokes previously purchased access is a business rule that must be explicit.
2. The current main schema has no refund or chargeback lifecycle, so it cannot reliably revoke access following a refund or chargeback.
3. The Storage read policy independently allows an eligible buyer to read the object directly; it must be kept consistent with any future entitlement revocation rules, not only the RPC.
4. The bucket enforces the 50 MiB size limit, but no MIME allow-list or file-signature validation is visible in this migration. Browser-supplied MIME metadata is not trustworthy.
5. The signed URL is created client-side. A server-side delivery endpoint would allow atomic download counters, expiry, replay protection, and a single authoritative authorization check if those controls are required.
6. The current frontend does not display a download count or expiry policy. No limit should be invented without an owner decision.

### Required acceptance tests after canonical schema selection

- Anonymous and non-owner customer access denied.
- Pending/unpaid/cancelled order access denied.
- Paid eligible customer receives only the expected private object.
- Refund/chargeback, delisting, and seller suspension follow the explicitly approved revocation policy.
- Wrong product ID, altered object path, or alternate bucket is denied.
- Oversized files, disallowed MIME types, extension mismatch, and invalid file signatures are rejected server-side.
- Signed URL expires as configured.
- If download limits are adopted: concurrent requests, expiry boundary, and replay cannot exceed the limit.
- Storage direct reads and RPC responses enforce the same entitlement decision.

## 6. Release blockers and safe next sequence

1. Select and reconcile one canonical schema generation; neither current live project matches the frontend contract.
2. Approve the commission policy base, percentage, effective date, and change authority.
3. Approve refund scope (full-only or partial), eligibility window, provider-fee treatment, and digital download revocation.
4. Approve whether delisting or seller suspension revokes existing buyer access.
5. Design and review migrations and trusted server endpoints against those decisions.
6. Validate SQL in isolated PostgreSQL, then run controlled multi-identity RLS, idempotency, concurrency, and browser tests.
7. Only after a real release gate and separate explicit activation approval may payment/refund/payout integrations be considered.

## 7. Explicit non-actions

No commission rate was invented. No refund or download policy was silently selected. No payment provider was selected. No live database, deployment, payment, refund, or payout was changed or activated.
