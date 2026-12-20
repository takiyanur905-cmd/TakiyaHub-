# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Repository implementation
- Responsive Bengali frontend: `index.html`.
- Supabase browser integration: `app.js`.
- Public-only configuration template: `config.js`.
- Core schema and RLS: `supabase/migrations/20261220000100_core_marketplace.sql`.
- RPC privilege hardening: `supabase/migrations/20261220000200_security_hardening.sql`.
- Secure order, private storage, entitlement and verified-payment ledger foundation: `supabase/migrations/20261220000300_orders_delivery_ledger.sql`.
- Admin order fulfilment transitions and order-status audit trail: `supabase/migrations/20261220000400_admin_order_operations.sql`.\n- Seller-scoped order view: `supabase/migrations/20261220000500_seller_order_view.sql`.
- First-admin one-time runbook: `supabase/ops/bootstrap_first_admin.template.sql`.
- Staging checks: `supabase/tests/staging_verification.sql` and `supabase/tests/order_delivery_ledger_verification.sql`.
- Static CI checks: `.github/workflows/quality.yml` and `scripts/check.js`.

## Implemented in code (not yet live-verified)
- Email/password signup, login, logout, and password-reset email request.
- Published product catalog.
- Authenticated seller applications and status display.
- Approved sellers can submit product metadata, upload a private digital file (max 50 MiB), and see listing status.
- Admin can review pending seller applications and listings. Digital-file listings require a private file record before approval.
- Customers can create an unpaid order request from a published listing and cancel their own pending unpaid order.
- Customers can see order status. A paid order will expose an entitlement-checked short-lived download link.
- Password recovery links can open a dedicated new-password form.
- Admin can advance verified paid orders from paid to processing/completed through a protected RPC; status changes are audit logged.
- Password recovery links can open a dedicated new-password form.
- Admin can advance verified paid orders from paid to processing/completed and processing to completed through a protected RPC.
- Private storage access is limited by seller ownership, admin role, or a paid/processing/completed customer order.
- Payment-to-ledger RPC is restricted to the Supabase `service_role`; ledger journals are append-only and balanced on posting.

## Critical payment boundary
No payment gateway is connected. The browser cannot mark an order paid. A trusted backend must verify the payment provider's webhook signature, provider reference, currency, amount and idempotency before calling `record_verified_order_payment` with a service-role JWT. Never place a service-role key in browser code. Commission amount is passed by that trusted backend; no commission rate or payment provider has been selected in this repository.

Refunds, seller payouts, and automated commission policy are not implemented. Do not accept customer funds until a provider and commercial terms are chosen, the webhook backend is implemented, and the complete staging tests pass.

## Deployment and live verification limits
The SQL migrations are committed to GitHub only; they have **not** been applied to Supabase in this work session. No live database credentials or connection were used. Frontend workflows and Storage policies have not been tested against a live project.

Not yet implemented or verified:
- Password recovery completion (setting a new password after following the recovery link).
- Secure first-admin bootstrap execution.
- Real payment provider and verified webhook backend.
- Refund workflow, seller payout workflow, and commission policy/reconciliation.
- Full automated database/security tests and deployed browser end-to-end tests.

## Staging procedure
1. Back up the staging project and review migrations 001, 002, 003, and 004 in order.
2. Apply all five migrations to a non-production Supabase project.
3. Configure `config.js` with the matching project URL and public anon/publishable key only.
4. Create separate customer, seller, and admin test accounts.
5. Follow both SQL verification files using actual JWT sessions.
6. Bootstrap the first admin only through the one-time SQL template after independently confirming the exact Auth UUID.
7. Before payments, implement a trusted webhook backend and verify its signature handling, amount/currency checks and idempotency.
8. Do not accept real funds until refunds, payouts, reconciliation and independent security review pass.

## Release Gate
Do not call TakiyaHub 100% complete until:
- All migrations are applied and verified in Supabase.
- All RLS policies, Storage policies and SECURITY DEFINER functions receive independent review.
- Signup, login, password recovery, and customer/seller/admin permissions pass.
- Admin order transitions enforce the paid → processing → completed lifecycle.
- Order creation, cancellation, verified payment, private download and complete order lifecycle pass end-to-end.
- Payment, refund, commission, payout, and ledger reconciliation pass.
- Deployed pages pass external-browser smoke tests.

## Run locally
Open `index.html` in a modern browser after setting `config.js`. Without valid Supabase configuration, the app intentionally displays a setup notice and does not pretend that real marketplace operations are available.
