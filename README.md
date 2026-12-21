# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Repository implementation
- Responsive Bengali frontend: `index.html`.
- Supabase browser integration: `app.js`.
- Public-only configuration template: `config.js`.
- Core schema and RLS: `supabase/migrations/20261220000100_core_marketplace.sql`.
- RPC privilege hardening: `supabase/migrations/20261220000200_security_hardening.sql`.
- Secure order, private storage, entitlement and verified-payment ledger foundation: `supabase/migrations/20261220000300_orders_delivery_ledger.sql`.
- Admin order fulfilment transitions and status audit trail: `supabase/migrations/20261220000400_admin_order_operations.sql`.
- Seller-scoped order view: `supabase/migrations/20261220000500_seller_order_view.sql`.
- Trusted database-admin guard for one-time first-admin bootstrap: `supabase/migrations/20261220000600_admin_bootstrap_guard.sql`.
- Digital-file approval guard verifies the actual private Storage object exists: `supabase/migrations/20261220000700_storage_object_approval_guard.sql`.
- Seller-only accrued payable summary RPC and account display: `supabase/migrations/20261220000800_seller_payable_summary.sql`.
- Seller payout requests, admin review and externally verified settlement journal (records settlement only after an external transfer is independently confirmed; it does not send money): `supabase/migrations/20261220000900_seller_payout_requests.sql`.
- First-admin one-time runbook: `supabase/ops/bootstrap_first_admin.template.sql`.
- Staging checks: `supabase/tests/staging_verification.sql`, `supabase/tests/order_delivery_ledger_verification.sql`, and `supabase/tests/release_gate_assertions.sql`.
- Static CI checks: `.github/workflows/quality.yml` and `scripts/check.js`.
- Read-only order/payment/seller-payout reconciliation diagnostics: `supabase/ops/reconciliation_diagnostics.sql` (staging/operator use only; no writes).

## Implemented in code (not yet live-verified)
- Email/password signup, login, logout, password-reset request and password recovery completion.
- Published product catalog.
- Seller applications, seller approval and status display.
- Approved sellers can submit product metadata and upload a private digital file (max 50 MiB).
- Admin listing moderation; digital-file listings require a registered private file before approval.
- Customers can create unpaid order requests and cancel their own pending unpaid orders.
- Paid customers can request an entitlement-checked short-lived download URL.
- Admin can advance paid orders to processing/completed and processing orders to completed through a protected RPC; status, actor, timestamp and optional admin note are audit logged.
- Sellers can view only their own order line items and accrued payable balance through privacy-scoped RPCs. They can request a payout within available accrued balance and cancel a request while it is pending. Admin can approve/reject; recording a payout as paid requires an externally verified transfer reference and posts a balanced settlement journal. This workflow does not initiate bank/MFS transfers or store verified payout destinations. Buyer contact details and other sellers' line items are not exposed.
- Payment posting is restricted to a trusted service-role backend; ledger journals are append-only.

## Critical payment boundary
No payment gateway is connected. The browser cannot mark an order paid. A trusted backend must verify the provider webhook signature, provider reference, currency (BDT), amount and idempotency before calling `record_verified_order_payment` with a service-role JWT; the RPC independently rejects non-BDT currency. Never place a service-role key in browser code. Commission amount is passed by that trusted backend; no commission rate or payment provider has been selected.

A seller payout-request and externally verified settlement-accounting workflow exists, but automated payout execution and payout-destination verification do not. Refund execution and refund-ledger handling are not implemented. A commercial commission rate is not selected. Do not accept customer funds until a provider and business terms are selected, signed webhook handling and refund support are implemented, settlement is verified, and the full staging tests plus independent security review pass.

## Refund workflow boundary

Customers can request a full or partial refund against their own verified paid BDT order, subject to remaining captured balance. They can cancel only a request that has not yet been reviewed. Admins can approve or reject; rejection requires a reason. Approval is not a money transfer. A separate active finance admin must confirm the settlement in an authenticated session before a trusted backend may record a provider-confirmed refund. The ledger posts only the cumulative incremental reversal and keeps the original payment journal immutable. Seller payable may become negative after a seller has already withdrawn; future earnings offset that debt. Provider integration, signed refund webhook verification, and real-money end-to-end testing remain release blockers.

## Deployment and live verification limits
Migrations 001–011 on the settlement branch are committed to GitHub only; they have not been applied to Supabase in this work session. The live Main project has schema drift/later migration history and requires a reconciliation before migration 011 can be safely applied. No live database credentials or connection were used. Storage policies, RPCs and frontend workflows have not been tested against a live project.

Not yet implemented or verified:
- Secure first-admin bootstrap execution.
- Payment provider integration and verified webhook backend.
- Live deployment and browser verification of the refund request/review UI; provider refund execution and webhook verification.
- Automated payout execution/destination verification; current payout feature only records requests and externally verified settlement.
- Commercial commission policy/reconciliation.
- Full automated database/security tests and deployed browser end-to-end tests.

## Staging procedure
1. Back up the staging project and independently review migrations 001 through 009 in order.
2. Apply all nine migrations to a non-production Supabase project.
3. Configure the deployment's `config.js` with the matching project URL and public anon/publishable key only. The committed template intentionally contains empty values.
4. Create separate customer, seller and admin test accounts.
5. Follow both SQL verification files using actual JWT sessions.
6. Bootstrap the first admin only through the one-time SQL template after independently confirming the exact Auth UUID and email; run as the trusted database administrator role. Migration 006 permits this privileged bootstrap while ordinary users remain blocked from changing roles.
7. Before payments, implement a trusted webhook backend and verify signature handling, amount/currency checks and idempotency.
8. Do not accept real funds until refunds, payouts, reconciliation and independent security review pass.

## Release and operations runbooks
- Staging/production fail-closed procedure: `supabase/ops/release_runbook.md`.
- Provider-agnostic payment/refund backend requirements: `supabase/ops/payment_refund_integration_spec.md`.
- Mandatory owner decisions before refund accounting implementation: `supabase/ops/refund_accounting_policy_gate.md`.

## Release Gate
Do not call TakiyaHub 100% complete until:
- All migrations are applied and verified in Supabase.
- All RLS policies, Storage policies and SECURITY DEFINER functions receive independent review.
- Signup, login, password recovery and customer/seller/admin permissions pass.
- Seller-only order visibility and admin order transitions pass role-based tests.
- Order creation, cancellation, verified payment, private download and complete order lifecycle pass end-to-end.
- Payment, refund, commission, payout and ledger reconciliation pass.
- Deployed pages pass external-browser smoke tests.

## Run locally
Open `index.html` in a modern browser after setting `config.js`. Without valid Supabase configuration, the app intentionally displays a setup notice and does not pretend real marketplace operations are available.

### Migration and live-database release blocker

- Six legacy SQL files are preserved under `supabase/legacy_migrations/` and are excluded from the active migration directory. The active migration inventory is checked by the dedicated CI release-gate job.
- [Migration and live-database reconciliation](supabase/ops/migration_inventory_blocker.md) records the verified mismatch between the connected Supabase project's game/demo-wallet schema and this repository's marketplace schema. Do not apply the marketplace migrations to that project until a reviewed staging/baseline plan is approved.
