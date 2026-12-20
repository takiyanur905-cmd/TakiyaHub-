# TakiyaHub API contract — v1

All routes below are server-side contracts to implement. They are not live endpoints yet. The browser must never perform privileged payment, refund, payout, ledger, or role-grant writes directly to Supabase.

## Authentication
- Supabase Auth issues the session; API validates the bearer token server-side.
- `GET /api/v1/me` — current profile and roles.
- `GET /api/v1/me/roles` — current user's roles only; backed by the restricted current_user_roles() RPC.
- `POST /api/v1/auth/logout` — revoke current session if server-managed sessions are enabled.

## Marketplace and features
- `GET /api/v1/features` — enabled feature catalog.
- `GET /api/v1/catalog/:feature` — public published listings only.
- `POST /api/v1/seller/listings` — create draft owned by authenticated seller.
- `PATCH /api/v1/seller/listings/:id` — update own draft; ownership immutable.
- `POST /api/v1/seller/listings/:id/submit` — submit for moderation.

## Customer
- `GET /api/v1/customer/orders` — only current customer's orders.
- `GET /api/v1/customer/orders/:id` — participant-checked order details.
- `POST /api/v1/checkout` — create pending order and payment intent using an idempotency key.
- `GET /api/v1/customer/entitlements` — paid digital products, course access, memberships and tickets.

## Seller
- `GET /api/v1/seller/overview` — seller-owned order and payable summaries.
- `GET /api/v1/seller/orders` — seller-owned orders.
- `GET /api/v1/seller/commissions` — approved, reversed and paid commission statement.
- `GET /api/v1/seller/statement` — seller-only totals for pending, gross approved, refund adjustments, reserved payouts, paid payouts and available balance; backed by `seller_commission_statement()`.
- `POST /api/v1/customer/campaign-checkout` — creates an idempotent manual-review payment order for an advertiser-owned advertising or sponsored campaign; does not activate a campaign.
- `POST /api/v1/customer/payments/:paymentId/submit-evidence` — customer submits `p_payment_method` (`bkash`, `rocket`, or `nagad`) and `p_transaction_id` after Send Money to the configured number; Finance must independently verify receipt before approval. Applies to advertising/sponsored campaigns and digital-product orders; this is manual review, not a payment gateway.
- `GET /api/v1/admin/campaigns?status=pending&limit=100` — finance/content admin queue for advertising and sponsored campaigns.
- `POST /api/v1/admin/campaigns/:campaignType/:campaignId/decision` — content/finance admin records approval, rejection or pause; activation requires both payment approval and content approval.
- `POST /api/v1/affiliate/clicks` — authenticated referrer creates an active-program click using a SHA-256 token hash.
- `POST /api/v1/affiliate/attribute-order` — customer binds their own unpaid order to a click token before payment.
- `GET /api/v1/affiliate/statement` — own paid-order affiliate commissions, refund adjustments and net earnings.
- `GET /api/v1/admin/affiliate-reconciliation` — finance/analyst reconciliation for affiliate commissions and unmatched attributed clicks.
- `GET /api/v1/admin/affiliate-programs?status=pending_review&limit=50&offset=0` — admin review queue for affiliate program applications.
- `POST /api/v1/admin/affiliate-programs/:id/decision` — approve, reject or pause an affiliate program with a mandatory audit reason.
- `GET /api/v1/seller/payouts` — own payout requests and status.
- `POST /api/v1/seller/payouts` — request payout; server calculates available payable balance.

## Admin
- `GET /api/v1/admin/overview` — role-filtered aggregate metrics.
- `GET /api/v1/admin/users` — user search; restricted to authorized admin roles.
- `GET /api/v1/admin/moderation` — pending listing queue.
- `POST /api/v1/admin/moderation/:id/decision` — approve/reject with reason and audit record.
- `GET /api/v1/admin/payments` — submitted payment evidence.
- `POST /api/v1/admin/payments/:id/decision` — finance role only; idempotent, validated state transition.
- `POST /api/v1/admin/refunds/:id/decision` — finance role only; requester cannot approve own refund.
- `POST /api/v1/admin/payouts/:id/decision` — finance role only; dual-control approval.
- `POST /api/v1/admin/payouts/:id/mark-paid` — requires verified external payment proof and separate approver.
- `GET /api/v1/admin/ledger` — read-only journal view.
- `GET /api/v1/admin/audit-logs` — immutable audit history.

## Mandatory API behavior
1. Validate JWT and derive actor identity from the token; never trust user_id in request bodies.
2. Check role and resource ownership on every request; RLS remains a second boundary.
3. Require idempotency keys for checkout, payment decisions, refunds, commissions and payouts.
4. Use database transactions and row locks for stock, event capacity, appointment slots and payable balance.
5. Validate every state transition against an explicit transition table.
6. Log privileged decisions with actor, timestamp, reason, request ID and before/after state.
7. Never expose provider secrets, service-role keys, private evidence paths or another user's private data.
8. Seller payouts are not assumed automated: verify seller payable, approve through a supported method, and retain proof.

## Standard error envelope
```json
{ "error": { "code": "FORBIDDEN", "message": "You are not allowed to perform this action.", "request_id": "opaque-id" } }
```
Use 400 for invalid input, 401 for missing/invalid authentication, 403 for denied role/ownership, 404 for inaccessible resources, 409 for state/idempotency conflicts, and 500 for unexpected failures.
