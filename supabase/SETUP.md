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
