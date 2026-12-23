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

- Migration history filename/version discrepancy was reconciled by PR #85; the 17-index migration is now registered as version `20261223101736`.
- Hosted Auth lifecycle, email confirmation/recovery, email-change confirmation, and role isolation tested with controlled synthetic accounts.
- Private Storage API and byte-signature validation tested end-to-end.
- Deployed desktop/mobile browser journeys tested in clean browsers.
- Provider eligibility, contract/fees, sandbox webhook/payment/refund/dispute/payout/reconciliation.
- Full encrypted off-site backup and verified restore.
- Independent security/accounting review, monitoring, incident response, rollback, and legal/privacy/consumer/tax review.

This document is a live release status reference. It does not authorize enabling real funds, provider connections, refund completion, payout transfers, or digital-file delivery.


## 17-index foreign-key performance remediation (2026-12-23)

**Status: APPLIED AND VERIFIED on the hosted TakiyaHub Supabase project** (`sgtxegownblxckdxlmbs`). PR #87 added the reviewed migration and test; PR #88 added the Supabase CLI non-transaction directive. Both PRs are merged and their current-head CI passed.

The migration `20261223101736_add_admin_fk_indexes_concurrently.sql` created exactly 17 indexes with sequential `CREATE INDEX CONCURRENTLY` statements. Each index was individually verified against its intended public table and leading column, with `pg_index.indisvalid = true` and `indisready = true`. Migration version `20261223101736` is present in `supabase_migrations.schema_migrations` and returned by the Supabase migration list.

### Scope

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

No table rows, RLS policies, grants, RPCs, payment settings, or payout settings were changed.

### Post-deployment checks

- All 17 indexes exist on their expected table and leading column.
- All 17 report `indisvalid = true` and `indisready = true`.
- Supabase Performance Advisor no longer reports the missing foreign-key index warnings; the remaining returned findings are informational unused-index notices (expected immediately after creating new indexes).
- Main Quality CI, including full-schema PostgreSQL Release Gate and browser smoke, passed after the migration directive was merged.
- GitHub Pages deployment for the resulting main commit succeeded.

### Backup and rollback note

The project is on the Free plan, which does not provide automatic daily backups. No manual logical backup was created during this operation because a database dump/CLI export was not available in the connected execution environment. This migration only adds indexes and does not modify table rows; each added index can be rolled back independently with `DROP INDEX CONCURRENTLY IF EXISTS public.<index_name>`, outside a transaction. A manual encrypted off-site backup and restore drill remain a separate production-readiness requirement.

### Future execution guidance

Keep the `-- pg-delta: transaction=false` directive. Use the Supabase CLI migration workflow for future environments; do not deploy this migration through the Supabase GitHub branching integration, which wraps migrations in transactions. If a concurrent build ever fails, inspect validity/readiness and remove only the invalid leftover index concurrently before retrying.
