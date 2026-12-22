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
- Hosted Auth lifecycle, email delivery, role isolation, and real Storage API behavior.
- Full off-site backup and successful restore.
- Full catalog/ACL/RLS crosswalk beyond the migration SQL-body comparison recorded below.

## Required safe sequence

1. Query the selected project's migration history and catalog read-only; do not apply DDL.
2. Preserve the confirmed 16/16 exact SQL-body comparison; separately resolve the nonmatching version identifiers and the missing account lifecycle migration. Never rewrite migration history to make identifiers appear aligned.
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
- Important discrepancy: the stored migration version values use 20261221230508–20261221230549, while repository filenames use 20261220000100–20261221081100. A read-only comparison fetched each stored `statements[1]` SQL body and each corresponding repository file: **all 16 of 16 matched exactly after normalizing CRLF to LF**. This proves the recorded SQL bodies match the first 16 repository migrations, but the version identifiers still differ. Do not edit the history table to rewrite versions.
- The repository also contains `20261222000100_account_lifecycle_controls.sql`, but no matching `account_lifecycle_controls` history entry exists. A read-only catalog check found `account_lifecycle_requests`, `account_deletion_blockers`, `account_deletion_product_files_to_remove`, and both lifecycle triggers absent. Of nine named lifecycle/digital-entitlement functions checked, only `can_read_digital_product_file(text)` exists; the other eight are absent. The existing function definition is the older published-listing-only implementation and does not reference `account_lifecycle_requests`; it is not evidence that the missing lifecycle migration was partially applied. The selected project currently reports no deployed Edge Functions, so the account-deletion worker is not deployed there.
- Fourteen public Marketplace tables were returned; all fourteen had RLS enabled. The catalog reported six rows in ledger_accounts and zero rows in the other thirteen public tables.
- Twenty-nine RLS policies were listed across public and storage schemas.
- Two Storage buckets exist and both are private: seller-application-documents (10 MiB; PDF/JPEG/PNG) and takiya-product-files (50 MiB; documented MIME allowlist). Both buckets currently have zero objects.
- Auth user count returned zero.
- Nineteen public SECURITY DEFINER functions were listed. Fourteen are executable by authenticated; none of the listed SECURITY DEFINER functions is executable by anon or PUBLIC. The authenticated-callable functions use an empty search_path and their source includes role/identity checks for intended operations. This is a source/ACL observation, not a substitute for adversarial role tests.
- Supabase Security Advisor reports 14 warnings for authenticated-callable SECURITY DEFINER functions. These appear to be intended RPCs (for example order creation, seller application, seller payout request, admin review, and entitlement checks), but each authorization path must be independently reviewed. Do not blindly revoke EXECUTE: that can break intended user flows. CI and a source review are not proof of hosted JWT/RLS behavior.

## Interpretation and next action

The selected project's schema is not empty: its 16 recorded migrations and 14 Marketplace tables show a substantial schema is present. The read-only crosswalk now confirms all 16 stored migration SQL bodies exactly match their corresponding repository files, while the migration version identifiers remain different. The account lifecycle migration is still absent, and its required tables, views, triggers, and most functions are not present; no Edge Functions are deployed. This remains a release blocker, not permission to apply or replay migrations. Preserve the current database and its migration table. A dedicated non-production target, backup/restore evidence, and explicit approval are still required before any DDL or deployment. No DDL, migration, Auth identity, email, Storage object, or data mutation was performed.
## Selected SECURITY DEFINER RPC review — read-only, 2026-12-22

Catalog review found 19 public SECURITY DEFINER functions. All 19 have an empty search_path; none is executable by anon; 14 are executable by authenticated. Five high-impact functions were reviewed from their live definitions:

- create_order(jsonb): requires an authenticated active customer profile; bounds item count and quantities; rejects duplicate product IDs and unavailable listings; locks product and seller-profile rows while validating; derives prices and totals from database rows. No issue found in the reviewed definition.
- admin_advance_order(uuid,order_status,text): requires an active Admin through is_admin(); locks the order row; allows only paid/processing to processing/completed transitions; bounds the audit note. No issue found in the reviewed definition.
- admin_review_seller_payout(uuid,text,text,text): requires an active Admin; locks the payout request; enforces requested→approved/rejected and approved→paid; requires a different Admin to confirm settlement; requires an external transfer reference and checks the seller-payable ledger balance before posting. This records an externally confirmed payout; it does not itself transfer money.
- request_seller_payout(bigint,text): requires an active seller; locks that seller's payable account before calculating ledger balance and outstanding requested/approved reservations; rejects requests exceeding available payable. No issue found in the reviewed definition.
- get_entitled_product_file(uuid): RELEASE BLOCKER in the selected hosted database. The current live definition checks a signed-in user and a fully verified payment, but does not require the buyer profile to be an active customer and does not consult item-level refund state. The live Storage read policy also calls the older can_read_digital_product_file(text), which lacks those buyer-state and item-refund checks. The repository's pending account-lifecycle migration replaces both functions with active-customer and per-order-item refund checks, but that migration is not applied to this project.

The two product-file buckets are private and currently contain zero objects; the frontend digital-file transfer gate remains disabled. This limits current exposure but does not make the live policy suitable for enabling uploads/downloads. Do not enable digital delivery until the reviewed migration is safely applied to an approved non-production target, hosted Storage/JWT tests pass, and the release approvals are complete. No grants, policies, functions, or database rows were changed during this review.
