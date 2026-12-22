# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Repository implementation
- Responsive Bengali frontend: `index.html`; Supabase browser integration: `app.js`; public-only configuration template: `config.js`.
- Active Marketplace migrations are in `supabase/migrations/`. Historical game/demo-wallet migrations are preserved under `supabase/legacy_migrations/` and are not part of the active Marketplace chain.
- Core schema, RLS, orders, private delivery, ledger, admin operations, seller views, bootstrap guard, storage approval, seller payable, payout requests, maker-checker, profile grants, seller legal documents, Seller NET accounting, and product Storage MIME metadata are represented by migrations 001–014.
- Migration 015 and 016 add live private-object guards for seller applications and product listings. They remain branch-only and are **not applied to the canonical primary project**.
- First-admin runbook: `supabase/ops/bootstrap_first_admin.template.sql`.
- Reconciliation diagnostics: `supabase/ops/reconciliation_diagnostics.sql` (read-only).
- SQL verification and release assertions: `supabase/tests/`; CI definitions: `.github/workflows/` and `scripts/check.js`.

## Implemented in code (hosted runtime still requires verification)
- Public email/password customer signup; new profiles default to active `customer`. Seller privileges require separate Admin approval; Admin cannot be assigned through public signup.
- Profile self-service updates are restricted to approved fields; role and activation state are not client-updatable.
- Published product catalog, seller applications, product metadata submission, Admin listing moderation and order operations.
- Customers can create unpaid order requests and cancel their own pending unpaid orders.
- Paid customers can request entitlement-checked short-lived download URLs. Actual private Storage upload/download and byte-signature validation remain release blockers; digital transfer remains fail-closed.
- Sellers can view only their own order items and accrued payable summary, request payouts within available payable balance, and cancel pending requests. Admin approval/rejection and externally verified settlement accounting exist; the application does not initiate bank/MFS transfers.
- Payment posting is restricted to a trusted service-role backend. Never place a service-role key in browser code.

## Approved accounting and refund boundaries
- Initial Marketplace commission is 0%; Seller NET is a seller payable, not Marketplace income.
- Multi-seller Seller NET is allocated proportionally to gross line sales, with leftover minor units distributed deterministically using Largest Remainder.
- Partial refunds reverse Seller NET cumulatively and proportionally. Any resulting negative Seller Payable is recovered from future Seller NET before further payouts.
- Refund requests apply to individual order items. Settled refund revokes entitlement only for the refunded item; other products in the same order retain access.
- These approved policies do not mean provider-connected refund execution is ready. Refund completion, payout settlement execution, and digital-file transfer remain disabled/fail-closed until all relevant release gates pass.

## Canonical project and migration state (verified 2026-12-22)
- The connected TakiyaHub Supabase organization currently lists one project: `sgtxegownblxckdxlmbs` (project name: TakiyaHub; status: ACTIVE_HEALTHY; region: ap-southeast-1). The browser config change in PR #38 points to this project and uses its public publishable key only.
- The live migration history currently contains Marketplace migrations 001–016. **Do not replay migrations 001–016.**
- The previously documented project ref `botosranvfrifjfudbtc` is not present in the currently connected TakiyaHub organization listing. Treat the earlier reference as stale until independently reconciled; do not run migrations or change configuration against it.
- No separate schema-compatible non-production staging project is currently listed. Do not create one or incur cost without explicit approval and upfront cost disclosure.
- The primary project's schema inventory and limitations are documented in `supabase/ops/migration_inventory_blocker.md`. This is a read-only inventory, not proof of hosted Auth, Storage, or browser journeys.

## CI and pull request status (2026-12-21)
- PR #4, Seller NET accounting and release gates, was merged to Main (merge commit `b9adac7cb26389e5362400e8e2f8176ba4321af5`). Main push workflow #1563 passed all 7 jobs.
- PR #6, post-merge release status documentation, remains Draft/Open and unmerged. Its recorded CI completed 8/8 checks successfully.
- Local browser smoke uses a mocked Supabase client. Disposable PostgreSQL tests use temporary databases. Neither proves hosted Auth/email/JWT, real Storage API behavior, deployed-domain browser behavior, provider transactions, backup restore, or independent external review.
- Do not report TakiyaHub as released or 100% complete until every applicable Release Gate has evidence.

## Release blockers
1. Dedicated schema-compatible hosted staging project. The known legacy staging project is incompatible. Do not create a new project or incur costs without explicit approval and cost disclosure.
2. Hosted Auth lifecycle: signup, confirmation email, login/logout/session refresh, password recovery, and customer/seller/admin isolation with authorized synthetic accounts.
3. Private Storage runtime: upload/download, cross-seller denial, content-signature validation, MIME/size restrictions, signed URL expiry/revocation.
4. Deployed desktop/mobile browser smoke, including direct-route refresh, against a verified public deployment URL.
5. Provider selection and written marketplace eligibility, BDT fees, refund/dispute/settlement terms; sandbox webhook, idempotency, refund and reconciliation tests.
6. Full off-site backup and verified restore. A schema dump or targeted snapshot is not a full backup.
7. Independent security and accounting review, including SECURITY DEFINER authorization paths and Seller NET/refund/payout reconciliation.
8. Production deployment, migrations and activation only after separate explicit approval and a documented rollback plan.

## Operational safety
- No real funds, provider connection, Auth-user creation, production DDL, paid service, deployment, refund completion, payout execution, or digital-file transfer without the corresponding separate approval.
- Do not reset, drop, or recreate the canonical primary database.
- For staging and production sequencing, use `supabase/ops/release_runbook.md`; its current migration inventory must agree with the canonical status above.
- Without valid public Supabase configuration, the app intentionally displays a setup notice rather than pretending marketplace operations are available.
