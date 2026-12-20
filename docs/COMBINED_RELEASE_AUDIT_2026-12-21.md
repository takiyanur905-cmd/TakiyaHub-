# TakiyaHub Combined Release Audit — 2026-12-21

> Historical live-project snapshot. Later repository drafts and disposable CI tests add Seller NET refund-delta and two-admin payout/refund controls, but they have not been deployed to the inspected live projects. Reconfirm project identity/schema and repeat all live checks before release.

## Executive status
**Release remains blocked.** This is a combined read-only review of both active Supabase projects, GitHub main migration/frontend contracts, Supabase security/performance/health checks, SECURITY DEFINER exposure, finance RPC definitions, trigger inventory, and the digital-download Edge Function. No live schema, data, grants, policies, buckets, functions, payments, refunds, payouts, or project settings were changed.

## Projects inspected
- Primary `TakiyaHub`: `botosranvfrifjfudbtc` — older game/wallet/referral schema; 15 recorded migrations.
- `TakiyaHub-Staging`: `gfayftyjrbpxnajxtcve` — Marketplace generation; Staging migration history includes financial, affiliate, campaign, digital-delivery and security-hardening changes.

## Supabase platform checks
### Primary TakiyaHub
- Supabase security/performance/health checks all reported complete.
- Security warning: 5 authenticated-callable SECURITY DEFINER functions. Catalog review confirms these are the intended signed-in user wallet/referral RPCs: referral apply, reward conversion, referral-code ensure, wallet ensure, and demo-cash transfer. They are not callable by anon. Each inspected body binds operations to `auth.uid()`; wallet conversion/transfer use idempotency keys and row/advisory locks.
- 7 SECURITY DEFINER functions total; 5 callable by authenticated, 0 callable by anon.
- Four unused-index informational findings; do not drop indexes without workload review.
- This is a legacy game schema, not a Marketplace schema. Its profile table has username and lacks Marketplace role/is_active columns.

### TakiyaHub-Staging
- Supabase security/performance/health checks all reported complete.
- Security warning: 32 authenticated-callable SECURITY DEFINER functions; 40 SECURITY DEFINER functions total; 0 callable by anon.
- Warning count is not itself proof of an authorization bypass: finance RPCs inspected explicitly check `is_finance_admin()`, and the role-management RPC checks `super_admin`. Every callable SECURITY DEFINER function still needs a systematic body/role/active-account/ownership audit. Do not blanket-revoke functions required by the admin UI.
- All 44 inspected public tables have RLS enabled.
- Previously recorded broad table grants remain a least-privilege issue, but the policy predicates restrict many reads to owners, participants, or authorized roles. Do not infer data exposure from grants alone.
- The Staging digital-download Edge Function is ACTIVE with JWT verification enabled.

## Finance RPC findings
The live Staging definitions inspected show:
- `admin_review_payment`, `admin_review_payout`, `admin_review_refund`, and `admin_complete_refund` require authenticated identity and `is_finance_admin()`; anon execution is denied.
- `admin_review_refund` blocks the refund requester from reviewing their own refund.
- `admin_review_payout` blocks a seller from reviewing their own payout and requires proof when marking paid.
- `request_refund` binds the request to the authenticated customer, only accepts approved payments, prevents amount exceeding remaining captured funds, and uses idempotency locking.
- `request_seller_payout` binds the seller to auth.uid(), checks seller verification, reserves outstanding requests, and uses idempotency/locking.
- `admin_complete_refund` still has the previously identified cumulative partial-refund commission-reversal defect: it inserts a cumulative target as a new adjustment rather than only the incremental delta. Two partial refunds can over-reverse commission.
- Live Staging payout/refund maker-checker and ledger lifecycle remain incomplete relative to release requirements. Disposable CI tests passing do not patch these live functions.
- Live payment approval creates commission rows but does not yet establish the complete seller-payable ledger lifecycle required for safe payout settlement.
- A payout proof/reference records an externally completed transfer; it does not initiate a transfer.

## Digital delivery findings
- Function `digital-product-download` is ACTIVE, JWT verification is true, validates the bearer token with Auth, checks delivery ownership/expiry/download limit, creates a 60-second signed URL, and calls a finalization RPC before returning it.
- CORS currently allows `*`; restrict to the canonical production frontend origin before release.
- `digital-deliveries` is private, but the bucket currently has no MIME allowlist. Define accepted MIME types and test upload/download limits before enabling.
- The function was inspected statically only; no customer/seller runtime browser test was run.
- Keep digital delivery disabled.

## Schema and frontend compatibility
- GitHub main frontend expects `profiles.role/is_active`, `products`, `product_files`, `seller_payout_requests`, `order_items`, `ledger_transactions`, and `ledger_entries`.
- Live Staging uses a separate `user_roles` model, `digital_products`, `digital_product_deliveries`, `payouts`, and journal-entry/journal-line ledger naming and a different order structure.
- Primary TakiyaHub is a game schema and also incompatible.
- Applying GitHub main migrations to either live project is unsafe without an approved schema reconciliation and data-preservation plan.
- Main frontend is the closer match to the current Marketplace frontend contract, but its generic `admin` role is not equivalent to Staging's separate finance/content/support/admin roles. This role model must be reconciled before selecting a production canonical schema.

## Trigger and ledger integrity inventory
Staging includes immutable journal-entry/line triggers and an after-insert balance guard; affiliate commission triggers run on order/refund status changes. Preserve these invariants in any forward migration. The live trigger inventory is catalog-only; no write-path runtime tests were performed.

## Release gate — consolidated
1. Decide and document the canonical Marketplace schema generation only after completing the role and frontend contract crosswalk.
2. Produce a forward-only migration and rollback/backup plan; do not replay main migrations blindly.
3. Test every SECURITY DEFINER RPC by anon, customer, seller, inactive account, support/content/finance/super-admin roles, plus invalid ownership and invalid state.
4. Fix live Staging partial-refund incremental commission reversal and complete seller-payable accrual, payout settlement journal, and distinct-actor controls.
5. Reduce broad direct table grants only after verifying every frontend and RPC dependency.
6. Restrict Edge Function CORS; set bucket MIME allowlist and verify private bucket/object policies.
7. Run disposable-database concurrency, idempotency, double-approval, double-settlement, partial-refund and download-limit tests.
8. Run external browser smoke tests for signup/login/reset/profile, seller onboarding/listing, checkout/payment review, refund, payout, and digital delivery.
9. Keep `PAYOUT_SETTLEMENT_ENABLED=false` and `DIGITAL_FILE_TRANSFER_ENABLED=false` until the corresponding release gates pass.

## Explicitly not done
No live migrations, SQL writes, grant changes, RLS edits, CORS edits, bucket changes, function deployments, user impersonation, payment/refund/payout transactions, external provider onboarding, paid services, project creation/deletion, or project pause/restore were performed.

## Evidence sources
- Supabase read-only project checks, table/migration inventories, SECURITY DEFINER catalog and function definitions, trigger catalog, storage catalog, and Edge Function source.
- GitHub main repository migration set and frontend dependency audit.
- Prior reports: `STAGING_TO_MAIN_SCHEMA_CROSSWALK_2026-12-21.md`, `STAGING_SECURITY_FUNCTION_GRANT_REVIEW_2026-12-21.md`, `STAGING_FINANCE_RPC_LEDGER_FINDINGS_2026-12-21.md`, `STAGING_RLS_POLICY_PREDICATE_REVIEW_2026-12-21.md`.
