# Primary Live pre-migration snapshot — 2026-12-21

Project: `botosranvfrifjfudbtc` (TakiyaHub, Free plan, PostgreSQL 17.12, ACTIVE_HEALTHY).

## Backup limitation
The project is on the Free plan. Supabase documents automated daily database backups for Pro/Team/Enterprise; Free projects should export with `supabase db dump` and retain off-site copies. No database password/CLI dump or backup-download capability was available in this session. This is therefore a targeted pre-change snapshot and compensation script, **not a full database backup**. The migration is a single transactional SQL migration; if it fails, its transaction rolls back. Do not treat this targeted snapshot as a general restore point.

## Pre-change data inventory
- profiles: 0
- orders: 0
- payment_records: 0
- ledger_transactions: 0
- ledger_entries: 0
- ledger_accounts: 5
- auth.users: 0
- storage.objects: 0

## Ledger account rows before migration
| code | name | type | currency | id |
|---|---|---|---|---|
| 1000 | Payment Clearing | asset | BDT | 883e9501-c0bc-4629-b4b1-d7c8174bc33d |
| 2000 | Seller Payable | liability | BDT | 027427ec-2e08-456d-bc73-ab9b04f541ae |
| 2100 | Customer Refund Payable | liability | BDT | 7d17ccf6-d32f-47a4-b316-ac7b5ac47ea1 |
| 4000 | Marketplace Commission Revenue | income | BDT | 392db66f-de85-41c8-b5a9-ea8c9e0e70f1 |
| 5000 | Payment Processing Expense | expense | BDT | 5d2741d7-2a57-4729-8515-85b275d1ded6 |

## Function / privilege snapshot
- Existing RPC: `public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)`.
- Existing function definition captured via `pg_get_functiondef` in the audit result.
- Before migration, service_role EXECUTE = true; authenticated EXECUTE = false.
- Existing balanced journal RPC exists.
- Ledger account 2200 was unoccupied.
- Ledger account 1000 exists, active, BDT asset.
- Seller-specific partial unique index on `ledger_accounts(seller_id)` exists.

## Compensation rollback
The exact previous payment-posting function body, original grant boundary, and guarded removal of the new unreferenced account 2200 are preserved in:
`supabase/ops/rollback/20261221080816_restore_previous_payment_posting.sql`.

This compensation rollback does not remove the migration-history row and must not be run after new payment ledger entries are posted without separately reconciling those entries.

## Execution gate
Only migration 013 is covered by this snapshot. Refund, Storage MIME, and delivery-evidence drafts are separate changes and are not included in this execution.
