# Canonical Supabase project reconciliation — 2026-12-22

## Decision recorded by the current Main browser configuration

The current Main browser configuration (config.js, merged by PR #43) points to:

- Project name: TakiyaHub
- Project ref: sgtxegownblxckdxlmbs
- Project URL: https://sgtxegownblxckdxlmbs.supabase.co
- Region: ap-southeast-1
- Status at read-only connector check on 2026-12-22: ACTIVE_HEALTHY

This is the selected project for the current browser configuration. It is not the same ref as the older project recorded in the historical migration inventory.

## Historical inventory is not transferable

The older documents supabase/ops/migration_inventory_blocker.md, supabase/ops/release_runbook.md, and the previous README section record project ref botosranvfrifjfudbtc and a point-in-time inventory of migrations 001–014. That inventory is evidence about that project only. It must not be represented as the migration history or schema state of sgtxegownblxckdxlmbs.

The old legacy ref gfayftyjrbpxnajxtcve is also not to be repurposed as staging. No assumption is made here about its present state.

## Current verified facts and unknowns

Verified read-only:
- The current Main browser URL matches the Supabase project URL returned for sgtxegownblxckdxlmbs.
- Supabase reports that project as active and healthy.
- The browser configuration contains a public publishable key, not a service-role key.
- No database migration, schema write, Auth-user creation, email, Storage object mutation, deployment, payment, refund, payout, or money movement was performed.

Not yet verified for sgtxegownblxckdxlmbs:
- Applied migration history and schema crosswalk against the repository's active migrations.
- Presence and correctness of Marketplace tables, constraints, triggers, functions, grants, RLS policies, and private Storage buckets.
- Hosted Auth lifecycle, email delivery, role isolation, and real Storage API behavior.
- Full off-site backup and successful restore.

## Required safe sequence

1. Query the selected project's migration history and catalog read-only; do not apply DDL.
2. Compare exact applied migration versions/checksums with the active repository migration chain. Record missing, extra, and divergent versions.
3. Inventory tables, columns, constraints, indexes, triggers, functions, ACLs, RLS policies, and Storage buckets; do not infer readiness from project health or browser configuration.
4. If the project is empty or incomplete, stop. Prepare a non-production migration plan and identify a dedicated staging target; do not apply migrations without explicit approval.
5. Establish an approved backup/restore method and verify restore in isolation before any schema changes.
6. Run hosted Auth and Storage tests only with an authorized, non-production test process. Do not create identities, send emails, or mutate Storage as part of a read-only review.
7. Keep production migration, deployment, provider activation, refund completion, payout execution, and digital delivery blocked until separate release gates and approvals pass.

## Release status

NOT RELEASED. The passing GitHub CI run uses disposable PostgreSQL fixtures and local browser smoke. It does not establish the hosted state of this selected Supabase project or prove that it is safe to migrate or use for live customer data.

## Read-only database inventory observed on 2026-12-22

Project ref: sgtxegownblxckdxlmbs.

- Migration history contains 16 entries. Their names correspond to the first 16 Marketplace migration names in the repository, ending with seller_application_live_object_guard and product_listing_live_object_guard.
- Important discrepancy: the stored migration version values are 20261221230508 through 20261221230549, while repository migration filenames use different version prefixes (for example 20261220000100, 20261221081000, and 20261221081100). Matching names do not prove exact migration-version/checksum equivalence. Reconcile the exact applied SQL/checksums before any migration decision; do not repair the history table manually.
- The repository also contains account lifecycle migration 20261222000100_account_lifecycle_controls.sql, but no matching account_lifecycle_controls entry appears in the selected project's migration history.
- Fourteen public Marketplace tables were returned; all fourteen had RLS enabled. The catalog reported six rows in ledger_accounts and zero rows in the other thirteen public tables.
- Twenty-nine RLS policies were listed across public and storage schemas.
- Two Storage buckets exist and both are private: seller-application-documents (10 MiB; PDF/JPEG/PNG) and takiya-product-files (50 MiB; documented MIME allowlist). Both buckets currently have zero objects.
- Auth user count returned zero.
- Nineteen public SECURITY DEFINER functions were listed. Fourteen are executable by authenticated; none of the listed SECURITY DEFINER functions is executable by anon or PUBLIC. The authenticated-callable functions use an empty search_path and their source includes role/identity checks for intended operations. This is a source/ACL observation, not a substitute for adversarial role tests.
- Supabase Security Advisor reports 14 warnings for authenticated-callable SECURITY DEFINER functions. These appear to be intended RPCs (for example order creation, seller application, seller payout request, admin review, and entitlement checks), but each authorization path must be independently reviewed. Do not blindly revoke EXECUTE: that can break intended user flows. CI and a source review are not proof of hosted JWT/RLS behavior.

## Interpretation and next action

The selected project's schema is not empty: its 16 recorded migrations and 14 Marketplace tables show a substantial schema is present. However, exact migration version values do not match the current repository filename versions, and account lifecycle migration is absent. This is a migration-history reconciliation blocker, not permission to apply or replay migrations. Preserve the current database and its migration table. Prepare a read-only crosswalk by comparing the SQL definitions and catalog state; stop on any divergence. No DDL, migration, Auth identity, email, Storage object, or data mutation was performed.

## Revision 1 — exact applied SQL crosswalk (read-only, 2026-12-22)

The selected project's migration-history table was inspected directly. Its columns include `version`, `statements`, `name`, `created_by`, `idempotency_key`, and `rollback`. For each of the 16 applied migration rows, the stored `statements` array contains one SQL statement. The MD5 of that stored SQL text was compared with the exact current repository migration file content (UTF-8 text); all 16 hashes and character lengths match exactly.

| Hosted history version | Migration name | Repository migration file | SQL MD5 match |
|---|---|---|---|
| 20261221230508 | core_marketplace | 20261220000100_core_marketplace.sql | exact |
| 20261221230510 | security_hardening | 20261220000200_security_hardening.sql | exact |
| 20261221230512 | orders_delivery_ledger | 20261220000300_orders_delivery_ledger.sql | exact |
| 20261221230514 | admin_order_operations | 20261220000400_admin_order_operations.sql | exact |
| 20261221230516 | seller_order_view | 20261220000500_seller_order_view.sql | exact |
| 20261221230518 | admin_bootstrap_guard | 20261220000600_admin_bootstrap_guard.sql | exact |
| 20261221230520 | storage_object_approval_guard | 20261220000700_storage_object_approval_guard.sql | exact |
| 20261221230522 | seller_payable_summary | 20261220000800_seller_payable_summary.sql | exact |
| 20261221230524 | seller_payout_requests | 20261220000900_seller_payout_requests.sql | exact |
| 20261221230534 | seller_payout_maker_checker | 20261220001000_seller_payout_maker_checker.sql | exact |
| 20261221230536 | profiles_self_update_column_grants | 20261220001100_profiles_self_update_column_grants.sql | exact |
| 20261221230538 | seller_application_legal_documents | 20261220001200_seller_application_legal_documents.sql | exact |
| 20261221230542 | seller_net_payable_accounting | 20261221080816_seller_net_payable_accounting.sql | exact |
| 20261221230544 | product_storage_mime_allowlist | 20261221080926_product_storage_mime_allowlist.sql | exact |
| 20261221230546 | seller_application_live_object_guard | 20261221081000_seller_application_live_object_guard.sql | exact |
| 20261221230549 | product_listing_live_object_guard | 20261221081100_product_listing_live_object_guard.sql | exact |

**Result:** the differing hosted version strings are a version-label discrepancy, not evidence of different SQL for these 16 migrations. Exact stored SQL text matches the corresponding repository file for all 16/16 rows. Do not rewrite or repair the hosted version values; the crosswalk is sufficient to identify the already-applied files and avoid replaying them.

**Remaining migration gap:** the repository's `20261222000100_account_lifecycle_controls.sql` has no corresponding applied history row. It remains unapplied on this project. This finding is not authorization to apply it. Review its dependencies, compatibility with the selected live schema, backup/restore evidence, and a separate non-production test before any release decision.

The crosswalk was read-only. No migration, DDL, history-table update, data, Auth, Storage, deployment, payment, refund, or payout mutation was performed.


## Revision 2 — account lifecycle dependency crosswalk and CI result (read-only, 2026-12-22)

The unapplied `20261222000100_account_lifecycle_controls.sql` was compared with the selected hosted catalog without executing the migration.

- All 52 required pre-existing column references across profiles, orders, order_items, seller_payout_requests, products, seller_applications, ledger_accounts, ledger_entries, product_files, seller_application_documents, and payment_records were present.
- Hosted enum catalog confirms the expected `order_status` labels (`paid`, `processing`, `completed`, `cancelled`, `refunded`), `listing_status` includes `archived`, and `seller_application_status` includes `rejected`.
- The existing `guard_profile_update_takiyahub` trigger invokes `public.guard_profile_update()`. The current function prevents unprivileged role/status changes; the lifecycle migration replaces its function body with an expanded audited-status guard while preserving that trigger name and event.
- The two refund relations `public.refund_requests` and `public.refund_request_items` are absent from the selected hosted project. The migration's refund helper is designed to fail closed for partial/missing refund schema, and the deletion finalizer explicitly blocks if the refund schema is unavailable. This remains a hard activation dependency, not a reason to bypass the check.
- The repository contains `supabase/functions/process-account-deletion/index.ts`, but the selected hosted project returned Function not found for that exact slug. The deletion worker is therefore not deployed there. The Edge Function source is not proof of hosted operation.

The latest CI for commit `7e7dd093b2e474fd3c45cc63d38fb2ae6bbd2f94` completed successfully:
- Quality workflow run `51025322204`: 7/7 jobs successful, including full-schema PostgreSQL Release Gate and desktop/mobile browser smoke.
- Combined refund/delivery workflow run `51025322228`: 1/1 job successful, including item-level refund allocation, concurrent reservation, delivery evidence and trusted-access grant tests.

These CI runs used disposable test databases. They do not prove hosted Auth/Storage behavior or authorize production migration/deployment. The account lifecycle migration remains unapplied; the deletion Edge Function remains undeployed; no live mutation was performed during this revision.


## Revision 3 — expanded lifecycle dependency check and latest CI (read-only, 2026-12-22)

A second, expanded catalog crosswalk checked 58 explicitly enumerated column references used by the lifecycle migration and its deletion worker across the hosted profiles, orders, order_items, seller_payout_requests, products, seller_applications, ledger_accounts, ledger_entries, product_files, seller_application_documents, and payment_records relations. All 58 references were present. This expands the earlier 52-column check to include order creation timestamps and all product-file metadata fields read by the worker. It does not resolve the separately confirmed missing refund tables.

CI for commit `8c674ed522c5985f955434f7a368e5e5668c7779` completed:
- TakiyaHub quality checks run `51025735454`: 7/7 jobs successful (browser smoke, staging payout maker-checker draft, seller NET payable, full-schema PostgreSQL release gate, static checks, migration release gate, payout maker-checker PostgreSQL).
- Combined delivery/refund draft runtime run `51025735194`: 1/1 job successful.

No live schema or data changes were made. These are disposable CI results and must not be interpreted as hosted integration evidence.
