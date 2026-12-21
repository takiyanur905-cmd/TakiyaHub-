# TakiyaHub staging and production release runbook

This runbook is deliberately fail-closed. A green GitHub static check is not a production release approval.

## 0. Safety rules

- Use a dedicated Supabase staging project first. Back up production before any production migration.
- Never paste a Supabase `service_role` key into `config.js`, browser code, chat, GitHub, or public logs.
- Keep real customer payments disabled until a provider, signed webhook verification, idempotency, refund handling, payout controls, reconciliation, and independent security review are complete.
- Never use real customer money for staging tests. Use provider sandbox credentials only after a provider has been selected and approved.
- Do not claim a step passed until its output has been inspected and recorded.

## 1. Repository and CI preflight

1. Confirm the intended GitHub repository and `main` commit.
2. Confirm the GitHub Actions quality workflow completed successfully for that exact commit.
3. Read the job steps and verify the exact commit SHA. Current branch CI includes static checks, disposable PostgreSQL execution of canonical migrations 001–016, Seller NET/refund/payout/RLS/concurrency/SECURITY DEFINER release assertions, and local desktop/mobile browser smoke with mocked Supabase Auth. It does not prove hosted Auth/email/JWT, real Storage API behavior, a deployed-domain browser journey, provider money movement, backup restore, or independent external review.
4. Record the commit SHA and CI run URL in the release evidence log.

## 2. Supabase staging preparation

1. Use only a dedicated, schema-compatible Marketplace staging project. The currently known legacy Staging project (`gfayftyjrbpxnajxtcve`) is a different schema generation and is not a valid target for this Main migration chain. Do not reset, rename, or repurpose it as a shortcut. The canonical primary project (`botosranvfrifjfudbtc`) already has migrations 001–014; do not replay those migrations on primary Live. Branch migrations 015–016 remain unapplied to Live.
2. Create or select the dedicated staging project; confirm region and project identity.
3. Take a database backup/export before applying migrations.
4. In the Supabase SQL Editor, confirm the active database role is a trusted owner role expected by the bootstrap guard (`postgres` or `supabase_admin`).
5. Apply the complete canonical Main migration chain, in filename order, to that dedicated empty/recoverable staging project only:
   - `20261220000100_core_marketplace.sql`
   - `20261220000200_security_hardening.sql`
   - `20261220000300_orders_delivery_ledger.sql`
   - `20261220000400_admin_order_operations.sql`
   - `20261220000500_seller_order_view.sql`
   - `20261220000600_admin_bootstrap_guard.sql`
   - `20261220000700_storage_object_approval_guard.sql`
   - `20261220000800_seller_payable_summary.sql`
   - `20261220000900_seller_payout_requests.sql`
   - `20261220001000_seller_payout_maker_checker.sql`
   - `20261220001100_profiles_self_update_column_grants.sql`
   - `20261220001200_seller_application_legal_documents.sql`
   - `20261221080816_seller_net_payable_accounting.sql` (013)
   - `20261221080926_product_storage_mime_allowlist.sql` (014)
   - `20261221081000_seller_application_live_object_guard.sql` (015)
   - `20261221081100_product_listing_live_object_guard.sql` (016)
6. Stop on the first SQL error. Do not skip a migration or continue against a partially migrated database. Do not apply branch migrations 015–016 to primary Live without a separate reviewed change plan and explicit approval.
7. Run the full-schema PostgreSQL Release Gate and the relevant SQL runtime suites from the exact branch commit. Save complete outputs. A static check alone is not a substitute for database execution.

## 3. First administrator and configuration

1. Create the intended owner account through Supabase Auth.
2. Copy the exact Auth user UUID and email from Supabase Auth > Users.
3. Review `supabase/ops/bootstrap_first_admin.template.sql`, replace both placeholders locally in the SQL Editor, and execute it once as the trusted database owner. Never commit the populated copy.
4. Verify the selected profile has role `admin` and `is_active=true`; verify no unintended admin accounts exist.
5. Configure the public Supabase project URL and anon/publishable key in the deployment's browser config. These are public values; never use a service-role key.
6. Configure and test Auth email delivery and password recovery using a controlled test account. Do not consider password recovery ready until the email arrives and the recovery flow completes in a browser.

## 4. Staging role and lifecycle tests

Use separate controlled accounts for customer, seller, and admin. Capture pass/fail evidence for each:

- Customer: signup, login, logout, password recovery, profile lifecycle, catalog visibility, order creation at database prices, unpaid cancellation, paid entitlement, and download authorization.
- Seller: application submission, admin approval/rejection, own product upload, rejection of missing/private-file mismatches, own order-item visibility only, payable summary, payout request bounds, one-open-request rule, and cancellation rules.
- Admin: login, seller/product moderation, order status transitions and audit notes, payout approve/reject, and marking paid only after an independently verified external transfer reference.
- Authorization: customer cannot access admin or seller-only records; one seller cannot read another seller's private orders, files, or payout requests; inactive users are blocked where required.
- Storage: bucket remains private; unauthorized users cannot obtain file contents or signed download URLs.
- Accounting: each posted order and payout journal balances; seller payable, commission, clearing, order totals, and transfer references reconcile; ledger rows cannot be updated or deleted by browser roles.
- Concurrency: test duplicate payment webhook delivery and concurrent order/payout actions with controlled staging data. Confirm idempotency and no over-reservation.

Run the detailed manual checklist in `supabase/tests/order_delivery_ledger_verification.sql`. Record account role, test case, expected result, actual result, timestamp, and evidence. Never include passwords, tokens, or private customer data in the log.

## 5. Payment, refunds, and seller settlement blockers

The owner has approved proportional Seller NET reversal on partial refunds and full recovery of any resulting negative Seller Payable from future NET earnings. The draft-only SQL and disposable CI tests cover that approved rule. Provider-connected refund execution is still not implemented; eligibility, tax/shipping/discount/provider-fee allocation, entitlement after refund, provider contract/webhooks, live schema deployment, and independent review remain open.

The current database payment-posting RPC is service-role-only; it is not a payment gateway integration. Before enabling customer payments:

1. Select a licensed/appropriate provider for the intended market and verify onboarding, fees, settlement timing, webhook signing, refund support, and payout capabilities.
2. Implement a server-side payment initiation and verified webhook endpoint. Verify signatures, amount, currency, order identity, event freshness, and idempotency. Keep secrets server-side.
3. Before provider-connected refunds, resolve the remaining decisions in `supabase/ops/refund_accounting_policy_gate.md`, including eligibility, taxes/shipping/discount/provider fees, entitlement and multi-seller allocation. The proportional Seller NET reversal and future-earning debt recovery rule are already owner-approved; do not reopen or reinterpret them.
4. Implement and test refunds, partial refunds if supported, chargeback/dispute handling, duplicate/replayed webhook protection, and balanced ledger reversals.
5. Implement provider-supported seller payout or a documented manual settlement process with destination verification, dual control, transfer proof, and reconciliation.
6. Have the payment and accounting design independently reviewed before real funds are accepted.

Migrations 009 and 010 record seller payout requests and add separate approval/payer attribution, rejection evidence, immutable payout lifecycle events, and accounting settlement only after an administrator independently verifies an external transfer. Migration 013 corrects Seller NET payment posting; migration 014 adds the product Storage MIME metadata allowlist. Branch migrations 015 and 016 add real private Storage-object checks to seller-application and digital-listing approval. Migration 010 does not send money or store verified payout destinations.

## 6. External browser smoke tests

After staging configuration and deployment, test the actual deployed site in a clean browser session on desktop and mobile:

- landing/catalog, navigation, signup, login, logout, recovery email, customer order, seller application, admin moderation, digital upload, entitlement download, order history, seller payable/payout request, admin payout review.
- Check console errors, failed network requests, responsive layout, direct URL refresh, session expiry, and unauthorized deep links.
- Confirm the deployed frontend points to the intended staging project, not production or an empty configuration.

## 7. Production release gate

Production may be considered only after all are true:

- [ ] All sixteen canonical migrations applied successfully to a dedicated schema-compatible staging project, with backup/rollback evidence. Production migration is a separate approval and execution gate; do not treat staging success as permission to apply migrations to Live.
- [ ] Database Release Gate assertions pass on the deployed database.
- [ ] Customer, seller, admin, and cross-account authorization tests pass.
- [ ] Auth email and password recovery pass end-to-end.
- [ ] Private Storage upload and entitlement delivery pass.
- [ ] Order, payment, refund, payout, and ledger reconciliation pass in provider sandbox.
- [ ] Concurrency, replay, and idempotency tests pass.
- [ ] Independent security review has no unresolved critical/high findings.
- [ ] External desktop/mobile browser smoke tests pass.
- [ ] Production secrets, monitoring, backups, incident contacts, and rollback are verified.
- [ ] Legal, privacy, consumer, tax, and payment-provider requirements for the operating jurisdiction are reviewed.

Until every applicable box has evidence, status remains **NOT RELEASED**. Do not advertise the marketplace as payment-ready or accept real customer funds.


## 8. Canonical primary-project catch-up (read-only inventory 2026-12-21)

The canonical primary project is `botosranvfrifjfudbtc`. Its live migration history contains Marketplace migrations 001–014, including Seller NET accounting (013) and product Storage MIME metadata (014). **Do not re-run migrations 001–014** and do not reset, drop, or recreate the project. Branch migrations 015 and 016 have passed disposable CI but are not applied to Live. The separate legacy Staging project (`gfayftyjrbpxnajxtcve`) is not schema-compatible with this Main-schema release and must not be treated as the staging target.

Current branch artifacts and order:
1. `supabase/migrations/20261221080816_seller_net_payable_accounting.sql` — migration 013; forward-only Seller NET posting correction. Applied to primary Live as history version `20261221080816` and verified.
2. `supabase/ops/drafts/main_schema_refund_lifecycle_2026-12-21.sql` — original refund request/review/completion ledger lifecycle draft. A combined dependency-ordered draft is available at `supabase/ops/drafts/combined_delivery_refund_request_review_2026-12-21.sql`; it creates delivery-evidence objects first and hard-disables refund completion. Disposable PostgreSQL review and independent security review are still required; do not apply to Live.
3. `supabase/migrations/20261221080926_product_storage_mime_allowlist.sql` — private product bucket MIME metadata and product-file row constraint. Applied to Live and verified; bucket remains private.
4. `supabase/ops/drafts/delivery_evidence_eligibility_2026-12-21.sql` — order-item delivery snapshot and evidence design. It remains a draft and needs a separate policy/security review before any activation. Digital delivery stays disabled.


Applied Live migrations (2026-12-21): `20261221080816_seller_net_payable_accounting` and `20261221080926_product_storage_mime_allowlist`. Targeted snapshots and compensation SQL are under `docs/live-snapshots/` and `supabase/ops/rollback/`. The primary project is Free plan; these artifacts are not a full off-site database dump.

Before any further production execution:
- Obtain a dedicated, schema-compatible staging project; the currently known legacy Staging project is not suitable.
- Apply the exact branch commit to staging in a disposable/recoverable environment, then run all SQL runtime, concurrency, RLS and Storage tests against that database.
- Inspect the complete SQL diff and verify every referenced table, constraint, policy, RPC signature, grant and dependency against the live schema inventory.
- Take a fresh recoverable production backup/export and verify a restore procedure before changing production. Record backup time, target project ref, migration checksums, operator, and rollback decision owner.
- Confirm the active project ref in the SQL session immediately before execution. Stop if it is not exactly `botosranvfrifjfudbtc`.
- Apply only the reviewed forward migration/drafts in the agreed order, one transaction/file at a time where supported. Stop on any error; never mark a migration applied manually to bypass an error.
- Run database Release Gate assertions, inspect migration history, table/column/index/constraint/function/grant/RLS inventories, and compare before/after row counts. Do not proceed if unexpected rows or objects change.
- The MIME metadata change alone does not validate uploaded file bytes. Keep digital upload/download disabled until server-side content-signature validation and private Storage API tests pass.
- Keep refund UI disabled until the refund schema is present, RPC authorization is reviewed, and real authenticated customer/Admin tests pass. Keep refund completion disabled until provider execution, evidence verification, second-admin controls, and accounting reconciliation are independently approved.

**Authorization boundary:** Prior permission to continue repository work or merge/deploy does not authorize production database DDL. No production migration, Auth-user creation, provider connection, payment/refund/payout, paid service, or production deployment may be initiated without the corresponding explicit approval. A generic “continue” is not approval to alter the canonical production database.
