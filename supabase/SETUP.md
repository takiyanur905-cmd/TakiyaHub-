# TakiyaHub — live setup and release status

**Status checked:** 2026-12-23  
**Website:** https://takiyanur905-cmd.github.io/TakiyaHub-/  
**Database:** canonical TakiyaHub Supabase project `sgtxegownblxckdxlmbs` (Postgres 17, ap-southeast-1).  
**Release state:** Website deployed; real-money transactions, payout settlement, and digital-file transfer remain blocked pending independent acceptance gates.

## Canonical project and migration state

- The frontend configuration selects the canonical TakiyaHub project `sgtxegownblxckdxlmbs`.
- The live project was verified ACTIVE_HEALTHY and Supabase reported **31 applied migration-history entries** on 2026-12-23.
- The repository currently contains **31 canonical SQL migration files** in `supabase/migrations`.
- **Migration-history discrepancy requiring reconciliation:** live Supabase history reports version `20261223052003` with name `consolidate_account_lifecycle_insert_policy`, while the repository file is named `20261223071500_consolidate_account_lifecycle_insert_policy.sql`. The SQL filename/version and live history must be reconciled from authoritative deployment records before any further migration is applied. Do not rename, replay, repair migration history, or apply this migration automatically.
- Historical project refs `botosranvfrifjfudbtc` and `gfayftyjrbpxnajxtcve` are not the canonical TakiyaHub deployment target.
- The older 2026-12-22 reconciliation snapshot and prior statements that only migrations 001–019 were live are superseded by the 31-entry live migration listing obtained on 2026-12-23.

## Implemented and verified

- Bengali-first catalog, search/filter/sort, cart, customer profile/order history, seller application and workspace, Admin moderation, account lifecycle, payout request/review UI, and Help Centre.
- Live schema includes Seller NET accounting, payout maker-checker columns and constraints, account lifecycle controls, least-privilege client grants, and hardened RPC execution privileges.
- Read-only live inspection confirmed the payout approval/rejection actor fields and constraints are present. The live `admin_review_seller_payout` function is SECURITY DEFINER with an empty search path, checks Admin authorization, attributes approvals/rejections, and **rejects `mark_paid`** with an explicit message that payout settlement is disabled pending the independent Release Gate.
- CI on PR #81 passed the full-schema PostgreSQL release-gate job, browser smoke, static checks, Seller NET tests, payout maker-checker PostgreSQL tests, and staging draft tests. The separate migration-release-gate job exposed a source-checker mismatch: it expected enabled settlement actor-attribution code even though the active migration intentionally disables settlement. This is a source-checker defect to correct; it is not evidence that settlement should be enabled.
- No live payout/customer rows were queried during the read-only review. No payout, payment, migration, or production mutation was performed.

## Required security boundaries

- Never put a Supabase service-role key, database password, SMTP password, payment secret, or webhook secret in GitHub or browser code.
- The browser may use only the public anon/publishable key.
- The 14 SECURITY DEFINER RPC authorization matrix and ACL/search-path regression checks passed in the PR #81 disposable full-schema test. Continue independent review where required; do not indiscriminately revoke authenticated application RPC entry points.
- Public customer signup is open. Seller/Admin privileges remain authorization-controlled.

## Payments, refunds, and seller payouts

- No payment gateway is selected or active.
- Order creation is not payment confirmation.
- No webhook signature verification or provider reconciliation is configured.
- A payout UI action that records a transfer reference does not send money.
- **Payout settlement remains disabled in the live RPC.** Do not enable it until legacy payout rows have an evidence-backed disposition, independent accounting/security review is complete, two-person approval and transfer confirmation are verified, and reconciliation tests pass.
- Initial Marketplace commission is 0%; Seller NET is seller payable, not Marketplace income.

## Digital product delivery

The product file delivery flow remains fail-closed. Before enabling it, verify private buckets, seller-only upload, server-side content-signature validation, size/MIME limits, customer entitlement, item-level refund revocation, signed URL expiry, and cross-customer denial using controlled hosted tests.

## Remaining release gates

- Reconcile the live migration-history version discrepancy against the authoritative deployment record; do not guess or rewrite history.
- Hosted Auth lifecycle, email confirmation/recovery, email-change confirmation, and role isolation tested with controlled synthetic accounts.
- Private Storage API and byte-signature validation tested end-to-end.
- Deployed desktop/mobile browser journeys tested in clean browsers.
- Provider eligibility, contract/fees, sandbox webhook/payment/refund/dispute/payout/reconciliation.
- Full encrypted off-site backup and verified restore.
- Independent security/accounting review, monitoring, incident response, rollback, and legal/privacy/consumer/tax review.

This document is a live release status reference. It does not authorize enabling real funds, provider connections, refund completion, payout transfers, or digital-file delivery.


## Reviewed 17-index rollout plan (2026-12-23)

**Status: migration prepared on a review branch; NOT merged and NOT applied to hosted Supabase.** The live preflight confirmed all 17 target columns are actual foreign-key columns and no valid ready B-tree index currently has the same leading column. Current table sizes are small (16–80 kB each), but production index creation will still use `CONCURRENTLY` to avoid blocking ordinary writes.

### Scope

The migration `20261223101736_add_admin_fk_indexes_concurrently.sql` adds exactly these 17 indexes:

| Table | Column(s) |
| --- | --- |
| `ledger_entries` | `account_id` |
| `ledger_transactions` | `created_by` |
| `order_items` | `order_id`, `product_id` |
| `order_status_events` | `actor_id` |
| `product_files` | `uploaded_by` |
| `products` | `seller_id` |
| `seller_application_documents` | `user_id` |
| `seller_applications` | `reviewer_id` |
| `seller_payout_events` | `actor_id`, `approved_by`, `paid_by`, `seller_id` |
| `seller_payout_requests` | `approved_by`, `paid_by`, `rejected_by`, `reviewed_by` |

No table data, rows, RLS policies, grants, RPCs, payment settings, or payout settings are changed.

### Pre-deployment checks

1. Confirm the canonical project is `sgtxegownblxckdxlmbs` and is healthy.
2. Take/confirm a recent recoverable database backup and record its timestamp.
3. Confirm migration history is still reconciled: live version `20261223052003` maps to the repository file of the same version (the PR #85 correction).
4. Re-run the catalog preflight: each target is a foreign key; no valid/ready index already covers the target as its leading key; inspect `pg_index.indisvalid` and `indisready` for any same-name remnants.
5. Merge the reviewed migration PR only after its current-head CI passes.

### Production application

Use a current Supabase CLI, linked explicitly to the canonical project. Do not run this file through the Supabase GitHub SQL integration or wrap it in a transaction: `CREATE INDEX CONCURRENTLY` cannot run inside a transaction block. Apply with the CLI migration workflow (for example, `supabase db push --remote`) after checking `supabase migration list --remote` and confirming that only the reviewed new migration is pending. The CLI must recognize and execute the concurrent-index statements outside a transaction. Never use `apply_migration` for this file.

Run the migration in a low-traffic window, sequentially (one index build at a time). The file sets a 5-second lock timeout so it fails rather than waiting indefinitely for conflicting locks. Monitor database CPU, I/O, connections, and application latency throughout. Stop if latency or resource pressure becomes material.

### Post-deployment verification

- Confirm all 17 named indexes exist on the expected table and leading column.
- Confirm every index has `indisvalid = true` and `indisready = true`.
- Re-run Supabase Performance Advisor and confirm the 17 missing-FK-index findings are cleared (or document any remaining finding).
- Check application smoke tests for Admin queues, seller pages, orders, and payout history.
- Record migration version, index catalog output, Advisor output, and deployment time.

### Failure and rollback

A failed `CREATE INDEX CONCURRENTLY` can leave an invalid index. Do not blindly rerun because `IF NOT EXISTS` may see the leftover name and skip rebuilding it. Inspect the specific index first; if it is invalid/not-ready, remove only that invalid index with `DROP INDEX CONCURRENTLY IF EXISTS public.<index_name>` outside a transaction, then retry the migration. For rollback after successful deployment, drop only these 17 indexes with `DROP INDEX CONCURRENTLY`, one at a time, after confirming the application is healthy and measuring the performance impact. Dropping indexes does not alter table data but can return the database to slower FK-related operations.

**Approval boundary:** this plan and migration do not authorize production application. Hosted Supabase remains unchanged until the reviewed PR is merged and the user separately confirms the production rollout.
