# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Repository implementation
- Responsive Bengali frontend: `index.html`.
- Supabase browser integration: `app.js` (source-level Auth lifecycle checks pass; live Auth email/session recovery remains unverified).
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
- Public email/password signup without prior approval, login, logout, password-reset request and password recovery completion. New profiles default to active `customer`; Seller privileges require a separate Admin-approved application, and Admin cannot be assigned through public signup.
- Profile self-service writes are limited to `display_name` and `phone`; account role, activation state and identity columns are not client-updatable (migration 011).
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

## Deployment and live verification limits
Migrations 001–010 and the Staging-specific accounting/payout drafts are repository artifacts; CI applies them only to disposable PostgreSQL fixtures. They have not been applied to a canonical live Marketplace Staging project in this work session. The available Supabase connection denied the current read-only inspection request, so current live schema/migration state could not be re-verified. Existing audit notes identify schema-generation mismatches between the repository and previously inspected Supabase projects. Storage policies, RPCs and frontend workflows have not been verified end-to-end against the currently intended deployed project.

Not yet implemented or verified:
- Secure first-admin bootstrap execution.
- Payment provider integration and verified webhook backend.
- Provider-connected refund execution, live refund-ledger reconciliation and unresolved customer eligibility/entitlement/provider-fee decisions.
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

## Latest verified repository CI (2026-12-21)
- Commit `598f20aa82ede698a13319f5315eb98ea7c5f723`; GitHub Actions Run 697 completed with all six jobs successful: static checks, migration release gate, isolated payout maker-checker, full-schema PostgreSQL release gate, Staging-shaped payout/refund draft integration, and Seller NET/refund/future-debt lifecycle tests.
- This is disposable-database evidence only. It does not prove live Supabase migration compatibility, provider integration, real Auth email delivery, or deployed browser behavior.
- PR #4 remains Draft/Open and unmerged. Do not report the Marketplace as released.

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
