# Legacy migration source search follow-up — 2026-12-21

## Scope and safety

Read-only GitHub source/provenance investigation. No Supabase SQL, migration, DDL, DML, grants, Storage, Auth, merge, or deployment actions were performed.

## Newly located quarantined marketplace SQL

The branch `fix/quarantine-legacy-migrations` at commit
`cca29629793f8a5df65cb059ac52238a362f77da` contains six preserved files under
`supabase/legacy_migrations/`:

- `202612200001_initial_marketplace.sql`
- `202612200002_admin_workflows.sql`
- `202612200003_security_hardening.sql`
- `202612200004_order_refund_workflows.sql`
- `202612200005_commission_admin_control.sql`
- `202612200006_refund_cumulative_limit.sql`

The branch history shows these files were deliberately preserved/quarantined in a sequence of commits on 2026-12-20, rather than deleted. The branch's `supabase/ops/legacy_migration_crosswalk.md` explicitly marks the crosswalk REVIEW ONLY and explains that these files describe an older marketplace schema generation (text `profiles.role/account_status`, `subtotal_minor`/commission/seller_due order shape, and legacy refund RPCs). It also states that their filenames do not appear in the connected project's applied migration history.

## Why these six files do not close the Main source gap

The live Main project history recorded in the existing reconciliation report has 30 entries. Its first 16 entries are the game/wallet/referral foundation and cleanup lineage, beginning with `20261220115754_takiya_hub_core_foundation` and ending with `20261220224745_remove_legacy_game_demo_wallet_tables`. None of the six quarantined marketplace filenames is an exact version/name match for those 16 records.

The six files are therefore useful historical marketplace evidence, but they are **not** the missing exact SQL source for Main's earlier game/wallet/referral migrations. They must not be inserted into the Main replay fixture as substitutes.

## Other branch provenance checked

- `foundation/core-platform` at `704df5750736944da7c0536e31edd6c0a5d9b52f` contains a separate `0001`–`0027` migration lineage. Its object names and workflow model differ materially from Main (including `payments`/`payouts`/`refunds` and `*_paisa` amounts versus Main's `payment_records`/`seller_payout_requests` and `*_minor` contract). It is not exact-source evidence for Main's timestamped migrations.
- The repository `main` tree also contains the six quarantined marketplace files, but not the missing timestamped Main foundation SQL.
- The already-recovered Main-specific Seller NET and Storage sources remain separately documented in `MAIN_LIVE_MIGRATION_SOURCE_RECONCILIATION_2026-12-21.md`; the Storage source's `REVIEW DRAFT ONLY` header remains unresolved and must not be silently removed.

## Updated conclusion

This search improves historical source discovery but does not make a full Main-history replay possible. Exact source for Main's first 16 game/wallet/referral foundation and cleanup migrations is still not established from the inspected repository branches.

Release remains blocked. Do not reconstruct SQL from live object definitions, relabel the `0001`–`0027` lineage, substitute the six quarantined marketplace files, apply any migration to Main, merge the PR, or deploy based on this finding.

## Next safe action

Continue provenance discovery for the exact Main timestamped foundation migrations using trusted Git history, repository artifacts, or a verified database backup/export. Any recovered source must be tied to the exact applied version and reviewed before inclusion in a disposable full-history fixture.
