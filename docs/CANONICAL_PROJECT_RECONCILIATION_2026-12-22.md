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