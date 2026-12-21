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
- Approved sellers can submit product metadata. Digital-file upload and download remain fail-closed pending content-signature validation and real Storage runtime verification.
- Admin listing moderation; digital-file listings require a registered private file before approval.
- Customers can create unpaid order requests and cancel their own pending unpaid orders.
- Paid customers can request an entitlement-checked short-lived download URL.
- Admin can advance paid orders to processing/completed and processing orders to completed through a protected RPC; status, actor, timestamp and optional admin note are audit logged.
- Sellers can view only their own order line items and accrued payable balance through privacy-scoped RPCs. They can request a payout within available accrued balance and cancel a request while it is pending. Admin can approve/reject; recording a payout as paid requires an externally verified transfer reference and posts a balanced settlement journal. This workflow does not initiate bank/MFS transfers or store verified payout destinations. Buyer contact details and other sellers' line items are not exposed.
- Payment posting is restricted to a trusted service-role backend; ledger journals are append-only.

## Critical payment boundary
No payment gateway is connected. The browser cannot mark an order paid. A trusted backend must verify the provider webhook signature, provider reference, currency (BDT), amount and idempotency before calling `record_verified_order_payment` with a service-role JWT; the RPC independently rejects non-BDT currency. Never place a service-role key in browser code. **Accounting release blocker:** branch migration 013 and its disposable PostgreSQL tests implement the approved initial 0% policy: captured BDT gross is Seller NET payable, Marketplace income is zero, and multi-seller allocation uses proportional gross plus deterministic Largest Remainder. Migration 013 is not applied to Live. Do not accept funds until the Main-schema accounting migration is independently reviewed and separately approved for Live.

A seller payout-request and externally verified settlement-accounting workflow exists, but automated payout execution and payout-destination verification do not. Main-schema refund lifecycle exists as a branch-only SQL draft with disposable PostgreSQL runtime and concurrency tests; provider-connected refund execution is not implemented. The initial commission policy is 0% and any later change requires fresh owner approval. Do not accept customer funds until a provider and business terms are selected, signed webhook handling and refund support are implemented, settlement is verified, and independent security review passes.

## Deployment and live verification limits
The connected Supabase project `TakiyaHub` (`botosranvfrifjfudbtc`) has Marketplace migrations 001–012 applied and catalog-verified. The live public schema has 14 Marketplace tables with RLS enabled; migration 012's private seller-evidence table and bucket are present. Branch migration 013 and Refund/Storage drafts have not been applied to Live. This confirms schema deployment only—not real Auth/email, real Storage upload/download, deployed browser, payment-provider, refund or payout journeys. CI applies migrations 001–013 to disposable PostgreSQL and exercises the branch-only refund, RLS and Storage metadata rules.

Not yet implemented or verified:
- Secure first-admin bootstrap execution.
- Payment provider integration and verified webhook backend.
- Provider-connected refund execution, live refund-ledger reconciliation, and unresolved completed-order/digital-entitlement/provider-fee decisions.
- Automated payout execution/destination verification; current payout feature only records requests and externally verified settlement.
- Initial 0% commission policy is approved; migration 013 must still be reviewed and approved before Live application.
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
- GitHub Actions Run #886 passed all six existing jobs on code commit `89044f2e`, including full-schema Main refund, debt recovery, fractional concurrent refund, RLS/RPC and Storage MIME metadata tests.
- Browser smoke coverage has now been added for desktop/mobile viewports using a mocked Supabase client; it checks page startup, catalog rendering, account navigation, signup invocation and horizontal overflow. It does not verify real Auth/email or hosted Storage. A new browser-smoke CI job is pending its first run.
- Disposable PostgreSQL evidence does not prove real Auth/email, hosted Storage upload/download, external deployment behavior, provider integration, or money movement.
- PR #4 remains Draft/Open and unmerged. Do not report the Marketplace as released.

## Release Gate
Do not call TakiyaHub 100% complete until:
- Approved migrations are applied and verified in Supabase after separate owner approval.
- All RLS policies, Storage policies, helper functions, triggers and SECURITY DEFINER call paths receive independent review.
- Real Auth signup, email confirmation, login, logout, recovery and customer/seller/admin JWT isolation pass using authorized test accounts.
- Real Storage upload/download, ownership denial, MIME/content-signature rejection, file-size limit and signed URL expiry pass.
- Deployed desktop/mobile pages pass external-browser smoke tests, including direct-route refresh.
- A provider is selected after fee/contract review; sandbox payment, webhook signature/idempotency, refunds, disputes and payout capability pass.
- Seller NET, refund, payout, provider clearing and ledger reconciliation pass independent accounting review.

## Run locally
Open `index.html` in a modern browser after setting `config.js`. Without valid Supabase configuration, the app intentionally displays a setup notice and does not pretend real marketplace operations are available.

### Migration and live-database release blocker

- Six legacy SQL files are preserved under `supabase/legacy_migrations/` and are excluded from the active migration directory. The active migration inventory is checked by the dedicated CI release-gate job.
- [Migration and live-database reconciliation](supabase/ops/migration_inventory_blocker.md) records the verified mismatch between the connected Supabase project's game/demo-wallet schema and this repository's marketplace schema. Do not apply the marketplace migrations to that project until a reviewed staging/baseline plan is approved.
