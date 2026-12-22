# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Repository implementation
- Responsive Bengali frontend: `index.html`; Supabase browser integration: `app.js`; public-only configuration template: `config.js`.
- Active Marketplace migrations are in `supabase/migrations/`. Historical game/demo-wallet migrations are preserved under `supabase/legacy_migrations/` and are not part of the active Marketplace chain.
- Core schema, RLS, orders, private delivery, ledger, admin operations, seller views, bootstrap guard, storage approval, seller payable, payout requests, maker-checker, profile grants, seller legal documents, Seller NET accounting, and product Storage MIME metadata are represented by migrations 001–014.
- Migrations 015–016 add live private-object guards for seller applications and product listings; migration 017 adds audited account lifecycle controls; migration 018 hardens client table privileges; migration 019 adds least-privilege authenticated seller listing write grants while retaining the existing RLS owner/status checks. These migrations are present on this work branch and remain **not applied to the canonical primary project**.
- First-admin runbook: `supabase/ops/bootstrap_first_admin.template.sql`.
- Reconciliation diagnostics: `supabase/ops/reconciliation_diagnostics.sql` (read-only).
- SQL verification and release assertions: `supabase/tests/`; CI definitions: `.github/workflows/` and `scripts/check.js`. Migration 018 has a dedicated disposable-PostgreSQL runtime test at `supabase/tests/client_table_privilege_hardening_runtime.sql`, and migration 019 has `supabase/tests/seller_product_client_write_grants_runtime.sql`; both are wired into the full-schema quality workflow.

## Implemented in code (hosted runtime still requires verification)
- Public email/password customer signup; new profiles default to active `customer`. Seller privileges require separate Admin approval; Admin cannot be assigned through public signup.
- Profile self-service updates are restricted to approved fields; role and activation state are not client-updatable.
- Published product catalog with Bengali search across title/summary/details, category filtering, price/name/newest sorting, paginated loading, product-detail dialog, and a session-persisted multi-item cart (quantity capped to the database limit).
- Customer profile self-service for display name and phone, itemized order history, unpaid-order cancellation, seller application status, and refund-request UI guarded by the release flag.
- Seller workspace for application evidence upload, service listing submission, own order/payable/payout views, and draft/rejected listing edit-and-resubmit UI. Migration 018 supplies the required column-level insert/update grants; the existing RLS policies remain the row-level authority.
- Admin workspace for seller evidence review, full product listing context and moderation, itemized order review/status history, account lifecycle review, payout request review, and guarded refund controls.
- Public Help Centre explains customer checkout, seller approval, refund review, payout boundaries, and disabled digital-file transfer.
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

## Canonical project and migration state (reconciled 2026-12-22)
- Current Main browser configuration selects TakiyaHub project `sgtxegownblxckdxlmbs` at `https://sgtxegownblxckdxlmbs.supabase.co`; read-only project metadata reported ACTIVE_HEALTHY.
- Historical inventory documents record a different project, `botosranvfrifjfudbtc`, and migrations 001–014 applied there as of 2026-12-21. **That inventory is not evidence of the schema or migration history of `sgtxegownblxckdxlmbs`.**
- Do not apply or replay any migration until the selected project's actual migration history and schema are reconciled read-only against the repository. No migration has been applied to the selected project by this reconciliation.
- The older project `gfayftyjrbpxnajxtcve` remains an incompatible legacy reference and must not be repurposed as staging.
- See `docs/CANONICAL_PROJECT_RECONCILIATION_2026-12-22.md` for verified facts, unknowns, and the required safe sequence.

## CI and pull request status (2026-12-22)
- Account lifecycle controls PR #34 is merged to Main as `fa4cf87c94ac428941d69ae5ed2c151106b93024`.
- Exact-main workflow run [50976723862](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50976723862) passed all 7 jobs for that code merge, including full-schema PostgreSQL Release Gate and browser smoke.
- The later post-merge checkpoint documentation is commit `989ce7801dc6c7ffb825d05ed278160fc4635a51`; it is documentation-only and no CI run is claimed for that commit.
- Local browser smoke uses a mocked Supabase client. Disposable PostgreSQL tests use temporary databases. Neither proves hosted Auth/email/JWT, real Storage API behavior, deployed-domain browser behavior, provider transactions, backup restore, or independent external review.
- Do not report TakiyaHub as released or 100% complete until every applicable Release Gate has evidence.

## Release blockers
The external acceptance register is EXT-01 through EXT-08 in `docs/POST_MERGE_RELEASE_CHECKPOINT_2026-12-22.md`. In summary:
1. Dedicated schema-compatible hosted staging project and migration/schema crosswalk.
2. Hosted Auth lifecycle, real email delivery, and role-isolation evidence.
3. Real private Storage API and byte-signature validation.
4. Verified non-production deployment URL and desktop/mobile browser journeys.
5. Provider eligibility, sandbox webhooks, refund/payout lifecycle, and ledger reconciliation.
6. Encrypted off-site backup and verified restore.
7. Independent security/accounting review against the exact release commit.
8. Production migration plan, backup/rollback, maintenance window, and separate explicit approval.

## Operational safety
- No real funds, provider connection, Auth-user creation, production DDL, paid service, deployment, refund completion, payout execution, or digital-file transfer without the corresponding separate approval.
- Do not reset, drop, or recreate the canonical primary database.
- For staging and production sequencing, use `supabase/ops/release_runbook.md`; its current migration inventory must agree with the canonical status above.
- Without valid public Supabase configuration, the app intentionally displays a setup notice rather than pretending marketplace operations are available.
