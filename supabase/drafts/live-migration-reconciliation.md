# Live migration reconciliation (read-only snapshot)

Date checked: 2026-12-22
Supabase project: TakiyaHub project `botosranvfrifjfudbtc`
Repository: `takiyanur905-cmd/TakiyaHub-`, default branch `main`

## Findings

- Live Supabase migration history contains **31** entries.
- The repository `supabase/migrations/` directory on `main` contains **16** SQL files.
- **14** repository migration files correspond to entries in Live history (matching by migration purpose/name, noting that the two profile/legal-document filenames use a different timestamp convention in Live).
- **17** Live history entries have no corresponding migration file in the current repository inventory:
  - 16 historical game/wallet-era migrations.
  - 1 later legacy cleanup migration: `remove_legacy_game_wallet_rpc_and_auth_trigger`.
- **2** repository migration files are not recorded as applied in Live:
  - `20261221081000_seller_application_live_object_guard.sql`
  - `20261221081100_product_listing_live_object_guard.sql`

## Index proposal validation

A read-only catalog query checked the 17 foreign-key columns listed in `index_uncovered_foreign_keys.proposal.sql`. All 17 still have no valid, ready, non-partial index with that FK column as its leading key. The proposal is therefore consistent with the current catalog snapshot.

## Safety and next steps

- No schema changes or data changes were made by this inspection.
- Do not apply or mark any migration as applied based on filename similarity alone.
- Recover/verify the exact SQL and deployment provenance for the 17 Live-only migration records, and determine whether the two repository-only guard migrations are intentionally pending or were applied outside tracked migration history.
- Reconcile this history in a dedicated reviewed change before any new Live migration is applied.
- The 17-index SQL remains a proposal under `supabase/drafts/`; it is not an approved migration.

This note records an observed snapshot, not proof of backup/restore or production integration testing.
