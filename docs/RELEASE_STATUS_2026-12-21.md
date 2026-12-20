# TakiyaHub release status — 2026-12-21

## Current repository state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Branch: `fix/seller-payable-net-earnings`
- Pull request: #4 — Draft/Open, not merged.
- Current verified branch head at this audit: `6cb73705525b23dc16aeb015e60782ef7105ddb6`.
- GitHub Actions Run #704 on that exact commit completed successfully: all six jobs passed.
- No live migration, deployment, payment, refund, payout, or money movement was performed.

## What CI Run #704 verified

All six disposable-runner jobs passed:

1. `static-checks` — JavaScript syntax, frontend DOM/source contracts, digital Storage access contract, payout maker-checker, auth lifecycle source contract, refund release boundary, Staging refund delta/maker-checker and SECURITY DEFINER matrix source contract.
2. `migration-release-gate` — reviewed migration inventory, active payout maker-checker contract and SQL delimiter checks.
3. `payout-maker-checker-postgres-test` — isolated PostgreSQL two-admin payout lifecycle, RLS and concurrent settlement.
4. `full-schema-postgres-release-gate` — canonical migrations 001–010 in disposable PostgreSQL, release assertions, payout lifecycle, payment earning recognition, affiliate refund delta math and concurrency.
5. `staging-payout-maker-checker-draft-test` — Staging-shaped disposable schema, refund delta/two-admin approval, payout lifecycle and concurrent refund/payout tests.
6. `seller-net-payable-postgres-test` — Seller NET payment/payout lifecycle, integrated refund debt/future-earning tests and ledger release assertions.

These are isolated fixture tests. They do not prove that a deployed Supabase project has the same schema, that migrations are safe to apply to it, or that real provider/Auth/browser flows work.

## Owner-approved accounting policy

- `orders.commission_paisa` is Seller NET payable, not Marketplace revenue.
- Partial refunds reverse Seller NET proportionally against original captured gross using cumulative target minus previously posted adjustments.
- The remaining refund portion reverses `marketplace_retained_clearing`, which remains an unclassified liability/clearing balance, not revenue.
- If the seller already withdrew the affected earnings, the Seller Payable debit becomes seller debt. All future Seller NET credits offset the full debt before another payout is allowed.
- Example: captured gross 10,000 paisa, Seller NET 1,000 paisa, refund 400 paisa: Seller NET reversal 40 paisa; retained-clearing reversal 360 paisa.

The policy record is `supabase/ops/refund_accounting_policy_gate.md`. The draft refund SQL is `supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql`.

## Release blockers that remain

1. **Canonical database selection and migration alignment.** Historical audit notes identify incompatible game/demo-wallet and Marketplace schema generations. The current Supabase connector inspection attempt returned a permission error, so current live project schema and migration history could not be rechecked. Do not apply Marketplace migrations to an existing project until exact identity, backup, schema and migration history are independently confirmed.
2. **Live Staging rollout and verification.** Draft payout/refund controls and payout event history have only been tested in disposable fixtures. They are not proven deployed to live Staging.
3. **Auth runtime.** Signup/login/logout/password reset/profile lifecycle source checks pass, but actual email delivery, session refresh and recovery completion have not been tested in a deployed browser.
4. **Independent security review.** The recorded SECURITY DEFINER inventory is a static/historical snapshot. A real JWT role/ownership matrix, negative/positive calls and independent review of live functions are still required.
5. **External browser smoke tests.** Real desktop/mobile user journeys and direct-route refresh have not been evidenced.
6. **Payment/refund provider integration.** No provider has been selected or approved. No signed webhook, checkout, provider-confirmed refund, or payout API is connected. No provider cost may be incurred without upfront disclosure and explicit owner approval.
7. **Remaining refund commercial decisions.** Eligibility, tax/shipping/discount/provider-fee treatment, entitlement after full/partial refund, multi-seller allocation and persistent-debt dispute/write-off terms remain separate decisions. The approved Seller NET proportional reversal and future-earning recovery rule must not be changed.
8. **Financial classification and independent reconciliation.** The retained-clearing residual is still a liability/holding balance pending documented classification. No commission rate is selected.

## Safe next sequence

1. Preserve Run #704 as the current verified CI evidence; any subsequent code/document commit requires its own CI verification.
2. Obtain read-only access to the intended Marketplace Staging project without changing its schema; confirm exact project identity, migrations, tables, grants, RLS, functions and storage.
3. Reconcile the canonical schema before preparing any forward-only migration. Keep existing game/demo-wallet data intact.
4. Resolve remaining owner/business and provider decisions, with all costs disclosed before any paid step.
5. Deploy only to a dedicated approved staging environment after backup and explicit approval; run live JWT and browser tests.
6. Obtain independent accounting/security review before any production release or real-money activity.

**Release decision: NOT RELEASED.** PR #4 must remain Draft/Open. No 100% completion claim is justified until the remaining live, provider, browser and independent-review gates have evidence.
