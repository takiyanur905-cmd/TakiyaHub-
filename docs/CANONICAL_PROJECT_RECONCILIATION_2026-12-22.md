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


## Follow-up exact migration SQL crosswalk — 2026-12-22

A read-only comparison was performed against the selected project sgtxegownblxckdxlmbs after retrieving each recorded schema_migrations.statements[1] value and the matching repository migration file at the reviewed PR head.

- All 16 recorded migration names map one-to-one to the first 16 active repository migration filenames.
- All 16 stored SQL statement strings match the corresponding repository file byte-for-byte (same lengths and exact string equality).
- The database's recorded version identifiers still differ from repository filename prefixes. This is a migration metadata/version naming discrepancy, but the exact SQL comparison now establishes that the 16 applied migration bodies match the reviewed repository files.
- No manual migration-history edits or migration replays are needed for these 16 entries. Preserve the existing version identifiers.
- 20261222000100_account_lifecycle_controls.sql remains unapplied: public.account_lifecycle_requests is absent and none of the four lease-aware worker RPC signatures exists in the selected project.
- Therefore the historical 16-migration crosswalk is reconciled at SQL-body level, but account lifecycle/worker deployment remains blocked pending a separately reviewed forward migration and a safe, approved release plan.

This was a read-only inspection. No DDL, migration, Auth identity, email, Storage object, deployment, or live data was changed.


## Worker lease migration candidate — 2026-12-22

The repository now contains a forward migration candidate at supabase/migrations/20261222000200_account_deletion_worker_lease.sql. It follows the existing account lifecycle migration 20261222000100_account_lifecycle_controls.sql and is included in the reviewed migration inventory and disposable full-schema CI sequence. The old ops/drafts copy is explicitly marked superseded and is no longer applied by CI.

This does not change the selected hosted project: its current migration history still ends at the 16 previously cross-checked migrations. The account lifecycle base migration and worker lease migration remain unapplied there. Do not deploy the Edge Function or apply either migration until independent review, backup/restore evidence, and explicit release approval are complete.
