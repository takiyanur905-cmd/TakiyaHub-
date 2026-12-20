# TakiyaHub release status — 2026-12-21

## Current repository state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Branch: `fix/seller-payable-net-earnings`
- Pull request: #4 — Draft/Open, not merged.
- Latest confirmed CI at the time of this record: Run 697, commit `598f20aa82ede6985a13319f5315eb98ea7c5f723`, all six jobs successful.
- Current branch head after documentation and SQL-comment updates: `cd58c431f8e5152718e0c905c2eda38752017776`. No CI run is yet attached to this exact head; rerun/verify CI before treating it as verified.
- No live migration, deployment, payment, refund, payout, or money movement was performed.

## What CI Run 697 actually verified

All six disposable-runner jobs passed:

1. `static-checks` — JavaScript syntax, frontend DOM/source contracts, auth lifecycle source contract, refund/payout guard contracts, and SECURITY DEFINER matrix report contract.
2. `migration-release-gate` — ten-file migration inventory, migration SQL delimiter checks, active payout maker-checker source contract.
3. `payout-maker-checker-postgres-test` — isolated PostgreSQL two-admin payout lifecycle, RLS and concurrent settlement.
4. `full-schema-postgres-release-gate` — canonical migrations 001–010 in a disposable PostgreSQL schema, release assertions, payout lifecycle, payment earning recognition, affiliate refund delta math and concurrency.
5. `staging-payout-maker-checker-draft-test` — Staging-shaped disposable schema with payout/refund drafts, two-admin refund and payout tests, refund and payout concurrency.
6. `seller-net-payable-postgres-test` — seller NET payment/payout lifecycle, integrated refund debt/future-earning tests and Seller NET ledger assertions.

These are isolated fixture tests. They do not prove that the deployed Supabase project has the same schema, that migrations are safe to apply to it, or that real provider/Auth/browser flows work.

## Owner-approved accounting policy

- `orders.commission_paisa` is Seller NET payable, not Marketplace revenue.
- Partial refunds reverse Seller NET proportionally against original captured gross using cumulative target minus previously posted adjustments.
- The remaining refund portion reverses `marketplace_retained_clearing`, which remains an unclassified liability/clearing balance, not revenue.
- If the seller already withdrew the affected earnings, the Seller Payable debit becomes seller debt. All future Seller NET credits offset the full debt before another payout is allowed.
- Example: captured gross 10,000 paisa, Seller NET 1,000 paisa, refund 400 paisa: Seller NET reversal 40 paisa; retained-clearing reversal 360 paisa.

The policy record is `supabase/ops/refund_accounting_policy_gate.md`. The draft refund SQL is `supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql`.

## Release blockers that remain

1. **Canonical database selection and migration alignment.** Existing audit notes identify incompatible Marketplace and game/demo-wallet schema generations. The current Supabase connector inspection attempt returned a permission error, so current live project schema and migration history could not be rechecked. Do not apply the ten Marketplace migrations to an existing project until its exact identity, backup, schema and migration history are independently confirmed.
2. **Live Staging rollout and verification.** Draft payout/refund controls and payout event history have only been tested in disposable fixtures. They are not proven deployed to live Staging.
3. **Auth runtime.** Signup/login/logout/password reset/profile lifecycle source checks pass, but actual email delivery, session refresh and recovery completion have not been tested in a deployed browser.
4. **Independent security review.** The recorded SECURITY DEFINER inventory is a static snapshot. A real JWT role/ownership matrix, negative/positive calls and independent review of the live functions are still required.
5. **External browser smoke tests.** The deployed frontend is not configured with a verified canonical Supabase public URL/key in the repository template; real desktop/mobile user journeys and direct-route refresh have not been evidenced.
6. **Payment/refund provider integration.** No provider has been selected or approved. No signed webhook, checkout, provider-confirmed refund, or payout API is connected. No provider cost may be incurred without upfront disclosure and explicit owner approval.
7. **Remaining refund commercial decisions.** Eligibility, tax/shipping/discount/provider-fee treatment, entitlement after full/partial refund, multi-seller allocation and persistent-debt dispute/write-off terms remain separate decisions. The approved Seller NET proportional reversal and future-earning recovery rule must not be changed.
8. **Financial classification and independent reconciliation.** The retained-clearing residual is still a liability/holding balance pending documented classification. No commission rate is selected.

## Safe next sequence

1. Re-run CI against the latest PR head and inspect all six job logs.
2. Obtain read-only access to the intended Marketplace Staging project without changing its schema; confirm exact project identity, migrations, tables, grants, RLS, functions and storage.
3. Reconcile the canonical schema before preparing any forward-only migration. Keep the existing game/demo-wallet data intact.
4. Resolve remaining owner/business and provider decisions, with all costs disclosed before any paid step.
5. Deploy only to a dedicated approved staging environment after backup and explicit approval; run live JWT and browser tests.
6. Obtain independent accounting/security review before any production release or real-money activity.

**Release decision: NOT RELEASED.** PR #4 must remain Draft/Open. No 100% completion claim is justified until the remaining live, provider, browser and independent-review gates have evidence.
