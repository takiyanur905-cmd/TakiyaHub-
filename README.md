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
- Profile column-level self-update restriction: `supabase/migrations/20261220001100_profiles_self_update_column_grants.sql`.
- Seller application business identifiers and private evidence uploads: `supabase/migrations/20261220001200_seller_application_legal_documents.sql`.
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
No payment gateway is connected. The browser cannot mark an order paid. A trusted backend must verify the provider webhook signature, provider reference, currency (BDT), amount and idempotency before calling `record_verified_order_payment` with a service-role JWT; the RPC independently rejects non-BDT currency. Never place a service-role key in browser code. **Accounting release blocker:** the current main-schema payment RPC treats `p_commission_minor` as a marketplace fee and credits income account `4000`, while the owner's confirmed policy treats the order's commission field as Seller NET payable and keeps the residual in an unclassified liability/clearing account. The separate Staging accounting draft targets a different schema generation and is not a drop-in migration. This semantic mismatch and multi-seller allocation must be reconciled and tested before accepting funds or merging a release.

A seller payout-request and externally verified settlement-accounting workflow exists, but automated payout execution and payout-destination verification do not. Refund execution and refund-ledger handling are not implemented. A commercial commission rate is not selected. Do not accept customer funds until a provider and business terms are selected, signed webhook handling and refund support are implemented, settlement is verified, and the full staging tests plus independent security review pass.

## Deployment and live verification limits
The connected Supabase project `TakiyaHub` (`botosranvfrifjfudbtc`) has been converted to the Marketplace schema with migrations 001–010. Live migrations 011 (`profiles_self_update_column_grants`) and 012 (`seller_application_legal_documents`) are also applied and catalog-verified. The live public schema has 13 tables with RLS enabled; migration 012's private seller-evidence table and bucket are present. This confirms schema deployment only—not real Auth, JWT-role, email, browser, payment-provider, refund or payout journeys. CI applies migrations 001–012 to a disposable PostgreSQL schema and checks the seller-evidence table, private bucket, RPC ACLs and RLS.

Not yet implemented or verified:
- Secure first-admin bootstrap execution.
- Payment provider integration and verified webhook backend.
- Provider-connected refund execution, live refund-ledger reconciliation and unresolved customer eligibility/entitlement/provider-fee decisions.
- Automated payout execution/destination verification; current payout feature only records requests and externally verified settlement.
- Commercial commission policy/reconciliation.
- Full automated database/security tests and deployed browser end-to-end tests.

## Staging procedure
1. Back up the staging project and independently review migrations 001 through 009 in order.
2. Apply migrations 001 through 012 in order to a disposable or dedicated non-production Supabase project after backup and identity verification.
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
- Current primary-project SECURITY DEFINER function-body review: `docs/PRIMARY_MARKETPLACE_SECURITY_DEFINER_REVIEW_2026-12-21.md`.

## Latest verified repository CI (2026-12-21)
- GitHub Actions Run `50693670707` passed all six jobs on commit `ff79a51e569e91e1dce2d3eabc054aebd72e6707`, including the full-schema disposable PostgreSQL path that applies migrations 001–012.
- Follow-up commits `6ee428a` and `461f6b6` update the migration-step label and add a global SECURITY DEFINER boundary assertion (fixed `search_path`, no effective anon EXECUTE, and exactly 14 authenticated-callable public SECURITY DEFINER RPCs). A fresh run for the new head is still required before claiming those additions are CI-verified.
- Disposable PostgreSQL evidence does not prove real Auth/email, JWT-role isolation, external browser behavior, provider integration, refunds, or payout execution.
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
