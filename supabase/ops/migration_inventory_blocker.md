# TakiyaHub migration inventory blocker

**Status: BLOCKED — do not apply migrations to Supabase yet.**

## Finding

The repository currently contains two generations of SQL files in
`supabase/migrations/`:

- Nine reviewed files using the newer `YYYYMMDDNNNNNN`-style version prefix,
  from `20261220000100_core_marketplace.sql` through
  `20261220000900_seller_payout_requests.sql`.
- Six older files using shorter version prefixes:
  - `202612200001_initial_marketplace.sql`
  - `202612200002_admin_workflows.sql`
  - `202612200003_security_hardening.sql`
  - `202612200004_order_refund_workflows.sql`
  - `202612200005_commission_admin_control.sql`
  - `202612200006_refund_cumulative_limit.sql`

Supabase migration tooling discovers SQL files in the migrations directory; the
older files cannot be treated as harmless documentation. Their schema and
RPCs use a different earlier data model, and the older order/refund files define
refund-request workflows that are not part of the currently approved,
provider-confirmed refund implementation.

## Why no automatic cleanup was performed

It is not known whether any of these migrations have already been applied to
the connected Supabase project. Deleting, renaming, or moving a migration that
is present in the database migration history can create drift or make future
deployments unsafe. Applying the newer migrations on top of an unknown older
schema may also fail or produce incompatible objects.

Therefore, do not:
- run `supabase db push` or paste the full migration folder into SQL Editor;
- delete or rename the six older files before checking the project's migration
  history and actual schema;
- assume that GitHub Actions success proves PostgreSQL migrations execute.

## Required operator resolution

1. Run [the read-only migration history query](inspect_migration_history.sql) in the correct Supabase project. It reads applied migration records only. If the history table is absent or access is denied, stop and investigate rather than assuming a clean database.
2. Independently run [the read-only live schema inventory](inspect_live_schema.sql). It lists selected public tables, routines, and private Storage bucket metadata. Keeping these queries separate allows schema inspection even if the migration-history relation is unavailable.
3. Inspect the Supabase migration history for this project (including
   `supabase_migrations.schema_migrations`, where accessible).
4. Determine whether any of the six older migrations were applied.
5. Compare the live schema against both migration generations and identify
   any data or RPCs that must be preserved.
6. Prepare a reviewed, explicit baseline/reconciliation plan. If none of the
   old migrations were applied, quarantine them outside the active migrations
   directory in a separately reviewed commit. If any were applied, write
   forward-only corrective migrations; do not rewrite deployed history.
7. Run all migrations against a disposable staging project, then run
   `supabase/tests/staging_verification.sql`,
   `supabase/tests/order_delivery_ledger_verification.sql`, and
   `supabase/tests/release_gate_assertions.sql`.
8. Only after successful staging verification may the Release Gate proceed.

## CI behavior

The ordinary static-check job reports migration inventory warnings without
misrepresenting them as application/database verification. A separate
`migration-release-gate` job runs `scripts/check-migration-inventory.js` and
fails the overall workflow while extra or missing SQL files remain. This is an
intentional release blocker, not a claim that the database has been fixed.
The live Supabase project has not been inspected or changed by this
repository-only audit.
