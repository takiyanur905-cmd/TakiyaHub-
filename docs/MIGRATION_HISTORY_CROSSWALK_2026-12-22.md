# Read-only migration history crosswalk — 2026-12-22

## Scope and safety

Target project: `sgtxegownblxckdxlmbs` (TakiyaHub; selected by Main browser config).

This is a read-only reconciliation record. No DDL, migration, migration-history repair, Auth-user creation, email, Storage object mutation, deployment, payment, refund, payout, or money movement was performed. Do not apply or replay migrations based on this document.

## Repository chain versus hosted migration history

The current Main repository contains 17 SQL migrations:

1. `20261220000100_core_marketplace.sql`
2. `20261220000200_security_hardening.sql`
3. `20261220000300_orders_delivery_ledger.sql`
4. `20261220000400_admin_order_operations.sql`
5. `20261220000500_seller_order_view.sql`
6. `20261220000600_admin_bootstrap_guard.sql`
7. `20261220000700_storage_object_approval_guard.sql`
8. `20261220000800_seller_payable_summary.sql`
9. `20261220000900_seller_payout_requests.sql`
10. `20261220001000_seller_payout_maker_checker.sql`
11. `20261220001100_profiles_self_update_column_grants.sql`
12. `20261220001200_seller_application_legal_documents.sql`
13. `20261221080816_seller_net_payable_accounting.sql`
14. `20261221080926_product_storage_mime_allowlist.sql`
15. `20261221081000_seller_application_live_object_guard.sql`
16. `20261221081100_product_listing_live_object_guard.sql`
17. `20261222000100_account_lifecycle_controls.sql`

The selected project's Supabase migration history contains 16 entries. Their names match repository migrations 1–16 in the same order. More importantly, the stored `statements[1]` SQL was read from each migration-history row and compared directly with the corresponding UTF-8 file fetched from Main. **All 16 stored SQL strings matched their repository files exactly (16/16).** Each hosted row contains one statement, and the stored statement character count matches the corresponding repository file content length.

| Repository migration | Hosted version | Hosted name | Name/order |
|---|---:|---|---|
| 001 core_marketplace | 20261221230508 | core_marketplace | exact SQL |
| 002 security_hardening | 20261221230510 | security_hardening | exact SQL |
| 003 orders_delivery_ledger | 20261221230512 | orders_delivery_ledger | exact SQL |
| 004 admin_order_operations | 20261221230514 | admin_order_operations | exact SQL |
| 005 seller_order_view | 20261221230516 | seller_order_view | exact SQL |
| 006 admin_bootstrap_guard | 20261221230518 | admin_bootstrap_guard | exact SQL |
| 007 storage_object_approval_guard | 20261221230520 | storage_object_approval_guard | exact SQL |
| 008 seller_payable_summary | 20261221230522 | seller_payable_summary | exact SQL |
| 009 seller_payout_requests | 20261221230524 | seller_payout_requests | exact SQL |
| 010 seller_payout_maker_checker | 20261221230534 | seller_payout_maker_checker | exact SQL |
| 011 profiles_self_update_column_grants | 20261221230536 | profiles_self_update_column_grants | exact SQL |
| 012 seller_application_legal_documents | 20261221230538 | seller_application_legal_documents | exact SQL |
| 013 seller_net_payable_accounting | 20261221230542 | seller_net_payable_accounting | exact SQL |
| 014 product_storage_mime_allowlist | 20261221230544 | product_storage_mime_allowlist | exact SQL |
| 015 seller_application_live_object_guard | 20261221230546 | seller_application_live_object_guard | exact SQL |
| 016 product_listing_live_object_guard | 20261221230549 | product_listing_live_object_guard | exact SQL |

**Version metadata note:** Hosted version values differ from repository filename prefixes, but this is not an SQL-content mismatch: direct comparison of the stored migration statements with the corresponding Main files returned exact matches for all 16 entries. Preserve the hosted version identifiers as-is; do not manually rewrite migration history or replay migrations.

## Read-only catalog cross-check

The selected project's current catalog returned:

- 14 public Marketplace base tables, all with RLS enabled.
- 29 RLS policies across public and Storage schemas.
- 19 public SECURITY DEFINER functions (23 public functions total).
- Expected core tables from migrations 001–016 are present, including profiles, seller applications and documents, products and product files, orders and order items, payment records, ledger tables, and payout request/event tables.
- Relevant triggers for ledger immutability, order status event capture, profile guarding, and payout event capture are present.
- Two private Storage buckets exist: `seller-application-documents` and `takiya-product-files`; both currently have zero objects.
- Auth user count is zero.

The exact SQL comparison above is stronger than a presence-only check for migrations 001–016: the stored statement text itself matches each repository migration file. Catalog inventory separately confirms the expected objects are present. This does not establish that all subsequent manual changes, hosted configuration, Auth/Storage behavior, or runtime flows are correct.

## Confirmed missing migration 017

Repository migration 017 is `20261222000100_account_lifecycle_controls.sql`. It is absent from the selected project's migration history.

A targeted catalog query also found none of its signature objects:

- Table `public.account_lifecycle_requests`: absent.
- Account lifecycle request/reactivation/deletion/admin-review functions: absent.
- Account lifecycle guard/process triggers: absent.
- Account lifecycle RLS policies: absent.

Thus account lifecycle controls are not installed in this selected hosted project, even though the migration is present in Main and passed disposable-database CI. Do not assume account deletion/reactivation controls are live.

## Decision

**Migrations 001–016 are reconciled: exact SQL content match (16/16).** The differing hosted version identifiers are metadata only; the stored SQL text matches the current Main files exactly. Migration 017 is demonstrably absent, so account lifecycle controls are not yet installed in this hosted project.

Safe next steps:

1. Preserve the hosted database and its 16 reconciled migration-history entries unchanged.
2. Prepare a separate reviewed migration plan for account lifecycle migration 017, including backup/restore evidence and a non-production runtime test. Any live DDL requires separate explicit approval.
3. Keep hosted Auth, email, Storage upload/download, account lifecycle, and real-money provider flows marked unverified until safe authorized test evidence exists.

## CI scope

Passing GitHub Actions tests use disposable PostgreSQL fixtures and local browser smoke tests. They validate repository SQL and application contracts in those fixtures; they do not prove that the selected hosted project ran identical SQL or that hosted Auth/Storage journeys work.
