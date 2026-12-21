# Main live migration-source reconciliation — 2026-12-21

**Scope:** Read-only inspection of the TakiyaHub Main Supabase project `botosranvfrifjfudbtc`.
**Branch:** `finance-settlement-main-schema`.
**Safety:** No SQL/DDL was applied. No Staging or Takiya Win resources were changed.

## Verified Main project identity

- Project: `TakiyaHub`
- Ref: `botosranvfrifjfudbtc`
- Region: `eu-west-1`
- Status at inspection: `ACTIVE_HEALTHY`
- PostgreSQL engine: 17

## Migration history evidence

The Main project's migration history contains the canonical marketplace migrations 001–010, followed by two additional Main-only migrations:

| Version | Name |
|---|---|
| `20261221080816` | `seller_net_payable_accounting` |
| `20261221080926` | `product_storage_mime_allowlist` |

Both exact SQL source files have now been recovered from repository branch `fix/seller-payable-net-earnings`; they were not present on `finance-settlement-main-schema` at the time of the initial review. Preserve the source and provenance below. Do not re-run either migration on Main: both versions are already recorded as applied.

## Read-only live schema evidence

### Recovered source provenance

| Main migration | Recovered source commit | Commit timestamp (UTC) | Commit message |
|---|---|---|---|
| `20261221080816_seller_net_payable_accounting` | [3634339028d9a6d2d56bd67ef45b246d88dd5615](https://github.com/takiyanur905-cmd/TakiyaHub-/commit/3634339028d9a6d2d56bd67ef45b246d88dd5615) | 2026-12-21 08:08:32Z | Align migration filename with applied primary-project version |
| `20261221080926_product_storage_mime_allowlist` | [759ba530d3ad499d4979ff87ab378a2a8569edcf](https://github.com/takiyanur905-cmd/TakiyaHub-/commit/759ba530d3ad499d4979ff87ab378a2a8569edcf) | 2026-12-21 08:09:38Z | Promote applied product Storage MIME migration to canonical migrations |

Both commits are on `fix/seller-payable-net-earnings`. The source filenames preserve the exact Main migration versions. The first source states it is a forward-only correction and depends on the canonical marketplace migration set 001–012. The second source contains a `REVIEW DRAFT ONLY` warning despite its commit message saying it promotes an applied migration; treat that discrepancy as a provenance/documentation warning, not as permission to re-run it. No source was reconstructed from live schema.

### Seller payable

- `public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)` live function definition matches the recovered Seller NET migration's `CREATE OR REPLACE FUNCTION` body, including its service-role gate, proportional Largest Remainder seller allocation, retained-liability residual, and grants.
- `public.get_seller_payable_summary()` exists.
- It is `SECURITY DEFINER`, marked `STABLE`, and has an empty `search_path`.
- Its current body matches the seller-facing summary function in repository migration `20261220000800_seller_payable_summary.sql`: it requires an authenticated active seller and returns that seller's active ledger-account balances.
- This match does **not** prove that the full `seller_net_payable_accounting` migration is represented in the repository. The migration may have changed other objects, grants, constraints, triggers, or data.

### Product storage MIME allowlist

The two current Storage buckets are private:

| Bucket | Max size | Current allowed MIME types |
|---|---:|---|
| `seller-application-documents` | 10 MiB | PDF, JPEG, PNG |
| `takiya-product-files` | 50 MiB | PDF, ZIP, EPUB, DOCX, XLSX, PPTX, TXT, CSV, JPEG, PNG, WebP, MPEG audio, MP4 audio, MP4 video |

The recovered Storage source commit is the exact source path/version and its live effects match the observed private bucket, 50 MiB limit, allowed MIME array, and validated `product_files_mime_type_allowlist` constraint. The source itself carries a `REVIEW DRAFT ONLY` header, so retain that discrepancy in the release record and do not replay it. This read-only comparison does not establish whether any other historical Storage changes were made outside the source.

### Existing finance RPC security metadata

The following inspected finance functions are SECURITY DEFINER with an empty search_path:

- `record_verified_order_payment`
- `get_seller_payable_summary`
- `request_seller_payout`
- `admin_review_seller_payout`

This is metadata verification only, not a full authorization or penetration test.

### Transaction table row counts

The following Main tables each returned zero rows at inspection time:

- `orders`
- `order_items`
- `payment_records`
- `ledger_transactions`
- `ledger_entries`
- `seller_payout_requests`
- `seller_payout_events`
- `seller_applications`
- `seller_application_documents`

This reduces the amount of existing business data to reconcile, but does not prove that no other dependent rows or manually-created database objects exist.


## Newly confirmed migration-version and chain mismatch

The active PR branch and the recovered source branch do not have the same migration inventory:

- `finance-settlement-main-schema` contains `20261220001100_order_refund_lifecycle.sql` as its migration 011.
- `fix/seller-payable-net-earnings` contains a different file with the same version, `20261220001100_profiles_self_update_column_grants.sql`, followed by `20261220001200_seller_application_legal_documents.sql`.
- Main's live history records the latter logical changes under different versions: `20261220230351_profiles_self_update_column_grants` and `20261220233145_seller_application_legal_documents`.
- Main also contains earlier foundation/legacy migrations absent from the active PR's canonical migration fixture, including `20261220115754` through `20261220122927` and `20261220224745_remove_legacy_game_demo_wallet_tables`.
- Main's latest recorded migration is `20261221080926`, while the PR refund migration is version `20261220001100`; therefore the PR's migration timestamp is older than already-applied Main history.

This is a separate hard blocker from SQL-source recovery. The active PR's migration 011 cannot be treated as a directly applicable next migration on Main, and its version collides with a different migration in the recovered source branch. Do not rename/re-version it blindly: first reconcile the canonical migration lineage, dependency order, and Main-only foundation changes, then assign a unique forward-only version for the refund migration and update every CI/script/document reference together.

## Release-gate decision

**Still blocked — do not apply migration 011 to Main yet.**

The two SQL sources are recovered and their inspected live effects match, so the original source-recovery gap is closed. The remaining compatibility gap is that the active feature branch does not yet reproduce the complete Main history in exact order. In particular, the recovered Seller NET source declares a dependency on canonical migrations 001–012, while the active PR branch's isolated release fixture currently applies only its own canonical migrations 001–011 plus its draft payout layer. Before any production migration:

1. Reconcile the full Main migration history, including the foundation migrations and both recovered SQL sources, into a disposable PostgreSQL fixture without re-running them on Main.
2. Resolve the Storage source's `REVIEW DRAFT ONLY` header against the migration commit and live evidence; do not silently remove the warning.
3. Apply migration 011 to that disposable full-history fixture and run refund, payout-reservation, Storage entitlement, RLS, and concurrency tests.
4. Re-check live Main migration history and object definitions immediately before any separately approved rollout.

No live database mutation, PR merge, or deployment is authorized by this report.
