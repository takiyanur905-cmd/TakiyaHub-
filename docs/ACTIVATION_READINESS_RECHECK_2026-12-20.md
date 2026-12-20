# TakiyaHub activation readiness recheck — 2026-12-20

## Decision

**NOT READY TO ACTIVATE.** This is a read-only recheck. No database writes, migrations, deployment, payment configuration, or money movement were performed.

## Live project identity and schema

Supabase project inventory returned:
- `botosranvfrifjfudbtc` — TakiyaHub primary, ACTIVE_HEALTHY, PostgreSQL 17.
- `gfayftyjrbpxnajxtcve` — TakiyaHub-Staging, ACTIVE_HEALTHY, PostgreSQL 17.
- `kqmntqjskwcoxkhcssat` — legacy takiya-win, INACTIVE.

Primary project table inspection still shows the older game/wallet/referral model (9 public tables), including `profiles`, `game_scores`, `demo_wallets`, `wallet_balances`, `wallet_transactions`, and referral tables. It does not contain the marketplace tables required by the current main frontend.

Staging has a different marketplace/accounting model:
- Payout table is `payouts`, with `amount_paisa`, `proof_uri`, `reviewed_by`, and `paid_at`; it is not `seller_payout_requests` / `amount_minor`.
- Accounting uses `journal_entries` / `journal_lines`, not the main branch `ledger_transactions` / `ledger_entries`.
- Digital products use `digital_products` and `digital_product_deliveries`, not `products` / `product_files`.
- The staging refund/commission model also uses its own schema and paisa units.

These are incompatible contracts, not safe interchangeable deployment targets.

## Current database security linter results

Read-only Supabase issue checks returned:
- Primary: 5 warning findings for authenticated execution of SECURITY DEFINER functions.
- Staging: 32 warning findings for authenticated execution of SECURITY DEFINER functions.

These warnings do not by themselves prove an exploit: each routine needs an individual authorization/body review. They do mean that a clean security gate cannot be claimed. Relevant guidance: https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable

## Source changes in this recheck

The main-branch draft `supabase/ops/drafts/payout_and_digital_entitlement_hardening.sql` was corrected so payout audit events are written once by the status-change trigger (not both by the RPC and trigger). Download entitlement checks now also require the exact verified payment amount/currency and a published digital-file product; Storage reads apply corresponding product/payment checks.

The release-gate SQL now asserts these conditions, checks that payout event history is trigger-captured exactly once, and verifies an immutability trigger on the payout audit table. The audit trigger also records the seller's original request note.

A new CI check validates balanced SQL dollar-quote delimiters across active migrations and SQL drafts. The latest GitHub Actions run for commit `0225f559615438c56044633ff9813087fd57426b` passed both jobs: JavaScript/DOM static checks and migration-inventory/SQL-delimiter checks. This is a source-level CI pass only, not a PostgreSQL syntax execution or database Release Gate pass.

**Important:** These are source-level draft/test changes only. The draft has not been applied or executed against a database, and no authenticated test users have verified it. The release-gate SQL has not been run. It is expected to fail until the selected canonical schema and all required migrations/patches are correctly staged.

## What must happen before activation

1. Choose one canonical schema. Do not merge the incompatible PR #1 schema or point the frontend at either existing database as-is.
2. Reconcile the full frontend table/RPC contract against that schema, including all function signatures, enum types, Storage object paths, and BDT minor-unit accounting.
3. Review and validate the corrected payout hardening draft against the exact migration definitions. Apply only on a dedicated test database after explicit owner approval.
4. Implement and test a complete refund lifecycle with separate approver and completer; a `refunded` status alone is insufficient.
5. Approve a commission policy/rate and record its version. No default rate is assumed.
6. Complete digital file server-side validation and test cross-customer denial, payment mismatch, expired/refunded order, seller suspension, replay, and concurrent download limits.
7. Review each SECURITY DEFINER function flagged by the linter and resolve or document every warning with evidence.
8. Run the SQL release gate, authenticated customer/seller/admin tests, two-person payout tests, ledger reconciliation, and external browser smoke tests.
9. Only then connect the public frontend and consider payments. Any provider cost must be disclosed and explicitly approved first.

## Owner-assisted checks that will be needed later

When the source and staging work is ready, the owner will need to perform browser checks using their own controlled accounts:
- customer signup/login/logout/password reset;
- seller application and admin approval;
- product upload/listing review and customer purchase/download;
- seller payout request, approval by Finance A, and settlement confirmation by Finance B;
- customer refund request, approval by Finance A, and completion by Finance B.

Do not send passwords, OTPs, private keys, or payment credentials in chat. No real funds should be used for these checks.
