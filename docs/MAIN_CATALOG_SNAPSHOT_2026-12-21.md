# Main catalog snapshot — 2026-12-21

**Project:** TakiyaHub Main, Supabase ref `botosranvfrifjfudbtc`  
**Database:** PostgreSQL 17.12  
**Latest applied migration:** `20261221080926_product_storage_mime_allowlist`  
**Evidence type:** read-only PostgreSQL catalog inspection; not a backup, pg_dump, historical migration replay, or data export.

## Why this snapshot exists

The first 16 historical Main migration SQL files remain unavailable. A safe catalog inspection can still preserve a reproducible record of the *current live definitions* that the proposed forward-only refund migration must coexist with. This is a compatibility reference only. It must never be relabelled as the missing original migration source.

The repeatable read-only query is in `scripts/capture-main-catalog-fingerprint.sql`. It reads the migration ledger, public table definitions and RLS/policy/index/trigger fingerprints, selected function definitions and ACLs, private Storage bucket settings, and selected row counts. It performs only SELECT statements.

## Captured Main facts

- Exactly **30** applied migration records; latest version `20261221080926`.
- **14/14** public application tables have RLS enabled; none has FORCE ROW LEVEL SECURITY.
- **22** public RLS policies were returned by the catalog inspection.
- No `refund_requests` or `refund_events` table exists in Main at capture time.
- Relevant live business data counts: orders 0, order_items 0, payment_records 0, ledger_transactions 0, ledger_entries 0, seller_payout_requests 0, seller_payout_events 0, seller_applications 0, seller_application_documents 0. Six ledger accounts exist. Counts are point-in-time only.
- Private Storage buckets:
  - `takiya-product-files`: private, 50 MiB maximum; 14 MIME types allowed.
  - `seller-application-documents`: private, 10 MiB maximum; PDF/JPEG/PNG allowed.
- PostgreSQL extension set includes `pgcrypto` in schema `extensions` and `uuid-ossp` in schema `extensions`.

## Public table catalog fingerprints

The MD5 fingerprint includes ordered column name/type/nullability/default metadata, constraints, indexes, non-internal triggers, RLS policies, and RLS flags. It is a drift-detection aid, not a cryptographic integrity proof or a complete schema dump.

| Table | RLS | Catalog MD5 |
|---|---:|---|
| ledger_accounts | on | `cf27320f160e079f8324ce64c101b145` |
| ledger_entries | on | `aeacc9254deff26f5e0826612c6c1a44` |
| ledger_transactions | on | `a26bc29ec66a01a7d974d956093990fe` |
| order_items | on | `cac18e3bf0c342bca349dc8e1552effd` |
| order_status_events | on | `7fb8068c5d70e4e2331218d20a996e26` |
| orders | on | `f9504b9c450475e5b4f6ec704e1a565d` |
| payment_records | on | `f9cbd6d6a9a0045b8e44aa2c67fbdcb3` |
| product_files | on | `79184093b12543e223a153f94067cc56` |
| products | on | `3034dc2420a750ceeff10cebf38343a0` |
| profiles | on | `b2d7c6e55e720914cc5e6d736ffb25c3` |
| seller_application_documents | on | `5e3422f927762447d5ea5400f508d13a` |
| seller_applications | on | `232d37c66128f7475cf4ede808b82798` |
| seller_payout_events | on | `3cce6f8acd81608f1aeea243d63de81f` |
| seller_payout_requests | on | `0c262bf2e6399241d82ea0a2bee3f97e` |

## Selected live function fingerprints

All selected functions below have an empty `search_path` setting. The SECURITY DEFINER functions are not thereby proven safe; caller checks, grants, ownership, and body semantics still require review.

| Function | SECURITY DEFINER | ACL | Definition MD5 |
|---|---:|---|---|
| admin_review_seller_payout(uuid,text,text,text) | yes | postgres, authenticated | `cb6aa9fe3e1ffc9db6b331fff8ddb06c` |
| can_read_digital_product_file(text) | yes | postgres, authenticated | `93ed7059f1bde599e994655ab1c71aab` |
| capture_order_status_change() | yes | postgres only | `b7215f025e923737474c73d67bf06ebc` |
| capture_seller_payout_event() | yes | postgres only | `93f597a1aedc7e0ed7c54aecb58c7616` |
| get_entitled_product_file(uuid) | yes | postgres, authenticated | `7594161026a615cc5e7f4531c83f6508` |
| get_seller_payable_summary() | yes | postgres, authenticated | `c627d5a153bb2502f70876b2a998a2ab` |
| guard_profile_update() | no | default ACL | `ccd445e420b3e62303559a6097e797e0` |
| is_admin() | yes | postgres, authenticated | `32cec9192965308a3ab02c67600eecaf` |
| record_verified_order_payment(uuid,text,text,bigint,bigint,text) | yes | postgres, service_role | `745594192b0a6bcd625d72f69d08b64a` |
| reject_ledger_mutation() | no | postgres only | `f525cd3f0eb77acd37feb7a59daa51ac` |
| reject_seller_payout_event_mutation() | no | postgres only | `182582b2970b383135deb1fd8148a208` |
| request_seller_payout(bigint,text) | yes | postgres, authenticated | `b7874448b89730c4e3d7bc90acec7fc6` |

## Important compatibility observations

1. Live Main's `get_entitled_product_file(uuid)` and `can_read_digital_product_file(text)` both require `payment_records.status='verified'`. A partial refund changes that status to `partially_refunded`; without a forward migration updating both functions, all product downloads for that order would be denied.
2. The feature migration's revised predicates are intended to preserve access to non-refunded items and revoke only the settled-refunded item. That behavior passed CI on a disposable database built from the feature branch's canonical migrations. It has not been installed on Main.
3. Main's payment RPC is service-role-only; its current ACL was read directly from `pg_proc.proacl`. Do not weaken it when integrating the refund lifecycle.
4. The existing payout RPC requires an explicit distinct administrator to confirm settlement after approval. Seller NET remains a liability, and the live payout ledger is immutable through triggers.
5. The product Storage bucket is private. Its RLS policy delegates customer download authorization to `can_read_digital_product_file`; therefore both the metadata RPC and Storage helper must be reconciled together.

## What this snapshot does not prove

- It does not recreate the missing first 16 historical SQL files or the unrecovered legacy game-wallet cleanup migration.
- It does not contain auth.users data, private file bytes, production data, hosted Supabase internal schemas, exact role ownership, all grants, every function body, or every extension object.
- An initial disposable Main marketplace compatibility fixture is now assembled under `supabase/tests/fixtures/main_catalog_compatibility/`. It applies canonical migrations 001–010 plus four recovered Main-specific SQL sources, then asserts the captured 14-table/22-policy/RLS, profile grants, seller legal documents, Seller NET payment RPC, payout audit, and Storage contracts. CI run `50829780788` passed all five jobs, including the full refund, payout, download-entitlement, and concurrency suites on this fixture. It remains a marketplace compatibility fixture, not an exact replay of Main's full historical chain or a full hosted-Supabase export.
- It cannot establish that the active branch's migrations 001–010 plus fixture-only compatibility sources exactly reproduce Main's 30-migration history.

## Current release boundary

PR #5 remains Draft and unmerged. Main has only been queried read-only. No production migration, data change, migration-ledger edit, merge, deployment, provider payment, or payout was performed.
