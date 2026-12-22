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

The selected project's Supabase migration history contains 16 entries. Their names match repository migrations 1–16 in the same order:

| Repository migration | Hosted version | Hosted name | Name/order |
|---|---:|---|---|
| 001 core_marketplace | 20261221230508 | core_marketplace | match |
| 002 security_hardening | 20261221230510 | security_hardening | match |
| 003 orders_delivery_ledger | 20261221230512 | orders_delivery_ledger | match |
| 004 admin_order_operations | 20261221230514 | admin_order_operations | match |
| 005 seller_order_view | 20261221230516 | seller_order_view | match |
| 006 admin_bootstrap_guard | 20261221230518 | admin_bootstrap_guard | match |
| 007 storage_object_approval_guard | 20261221230520 | storage_object_approval_guard | match |
| 008 seller_payable_summary | 20261221230522 | seller_payable_summary | match |
| 009 seller_payout_requests | 20261221230524 | seller_payout_requests | match |
| 010 seller_payout_maker_checker | 20261221230534 | seller_payout_maker_checker | match |
| 011 profiles_self_update_column_grants | 20261221230536 | profiles_self_update_column_grants | match |
| 012 seller_application_legal_documents | 20261221230538 | seller_application_legal_documents | match |
| 013 seller_net_payable_accounting | 20261221230542 | seller_net_payable_accounting | match |
| 014 product_storage_mime_allowlist | 20261221230544 | product_storage_mime_allowlist | match |
| 015 seller_application_live_object_guard | 20261221230546 | seller_application_live_object_guard | match |
| 016 product_listing_live_object_guard | 20261221230549 | product_listing_live_object_guard | match |

**Important:** Hosted version values do not equal the repository filename version prefixes. The available migration history response exposes version and name, not the original SQL body or a checksum. Therefore the 16 name/order matches do not prove byte-for-byte or semantic equivalence of the SQL that was executed. Do not manually update `supabase_migrations.schema_migrations` and do not replay these migrations.

## Read-only catalog cross-check

The selected project's current catalog returned:

- 14 public Marketplace base tables, all with RLS enabled.
- 29 RLS policies across public and Storage schemas.
- 19 public SECURITY DEFINER functions (23 public functions total).
- Expected core tables from migrations 001–016 are present, including profiles, seller applications and documents, products and product files, orders and order items, payment records, ledger tables, and payout request/event tables.
- Relevant triggers for ledger immutability, order status event capture, profile guarding, and payout event capture are present.
- Two private Storage buckets exist: `seller-application-documents` and `takiya-product-files`; both currently have zero objects.
- Auth user count is zero.

This is a presence-level catalog cross-check, not a complete definition-level proof. It does not establish that every column, constraint, index, trigger body, function body, ACL, RLS expression, Storage setting, or historical migration side effect exactly matches the current SQL source. The migration table has no checksum evidence in the returned inventory.

## Confirmed missing migration 017

Repository migration 017 is `20261222000100_account_lifecycle_controls.sql`. It is absent from the selected project's migration history.

A targeted catalog query also found none of its signature objects:

- Table `public.account_lifecycle_requests`: absent.
- Account lifecycle request/reactivation/deletion/admin-review functions: absent.
- Account lifecycle guard/process triggers: absent.
- Account lifecycle RLS policies: absent.

Thus account lifecycle controls are not installed in this selected hosted project, even though the migration is present in Main and passed disposable-database CI. Do not assume account deletion/reactivation controls are live.

## Decision

**Migration reconciliation remains BLOCKED.**

The evidence supports that the hosted project has a substantial Marketplace schema and that the first 16 migration names/order correspond to the repository chain. It does not prove exact SQL equivalence because hosted version identifiers differ and no applied-SQL checksum is available. Migration 017 is demonstrably absent.

Safe next steps:

1. Preserve the hosted database and migration history unchanged.
2. Obtain an authoritative record of the exact SQL originally applied (deployment logs, CI artifacts, or a trusted migration archive) and compare it to the current repository files.
3. If no authoritative SQL/checksum evidence exists, treat the 16 entries as name/order matches only; do not rewrite history to manufacture equivalence.
4. Prepare a separate reviewed migration plan for account lifecycle controls, including backup/restore evidence and a non-production runtime test. Any live DDL requires separate explicit approval.
5. Keep hosted Auth, email, Storage upload/download, account lifecycle, and real-money provider flows marked unverified until safe authorized test evidence exists.

## CI scope

Passing GitHub Actions tests use disposable PostgreSQL fixtures and local browser smoke tests. They validate repository SQL and application contracts in those fixtures; they do not prove that the selected hosted project ran identical SQL or that hosted Auth/Storage journeys work.
