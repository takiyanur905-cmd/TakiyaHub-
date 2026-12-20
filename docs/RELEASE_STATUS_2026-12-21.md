# TakiyaHub release status — 2026-12-21

## Current repository and CI state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Branch: `fix/seller-payable-net-earnings`
- Pull request: #4 — Draft/Open, not merged.
- Current branch head at the time of this documentation refresh: `fed42089e9722420c81f7e1f3ea037023a3329ef`.
- GitHub Actions Run #50690120141 completed successfully on code-and-documentation commit `3537a991d515942f559d9bfec97a12f2cab2bedb`: all six jobs passed.
- Two subsequent documentation-only commits (`6f28d823d312ea427ad2ab35e075f5a5982369cc` and `fed42089e9722420c81f7e1f3ea037023a3329ef`) have no check-runs attached yet; they are not claimed as CI-verified.
- No live migration, deployment, payment, refund, payout, or money movement was performed.

## What Run #50690120141 verified

All six jobs passed on the exact current branch head:

1. `static-checks` — JavaScript syntax, frontend DOM references, digital Storage access contract, payout maker-checker and legacy preflight, payout actor attribution, extended payout coverage, payout UI settlement guard, multi-seller commission allocation, auth lifecycle source contract, refund and digital transfer release boundaries, Staging refund/maker-checker source checks, and SECURITY DEFINER RPC authorization matrix source contract.
2. `migration-release-gate` — reviewed migration inventory, active payout maker-checker contract, and SQL dollar-quote delimiter checks.
3. `full-schema-postgres-release-gate` — migrations 001–010 applied in disposable PostgreSQL; full release assertions; legacy payout preflight; payout lifecycle/RLS; payment earning recognition; affiliate partial-refund delta regression; concurrent settlement race.
4. `payout-maker-checker-postgres-test` — disposable PostgreSQL two-admin payout lifecycle, RLS and concurrent settlement.
5. `staging-payout-maker-checker-draft-test` — disposable Staging-shaped schema with Seller NET and refund drafts; two-admin approval; refund and payout concurrency.
6. `seller-net-payable-postgres-test` — payment/payout Seller NET lifecycle; integrated refund debt and future NET offset; ledger release assertions.

These are disposable fixture tests. They do not prove the connected live Supabase project is the Marketplace database or that real provider/Auth/browser journeys work.

## Fresh read-only Supabase audit

Connected project: `TakiyaHub`, ref `botosranvfrifjfudbtc`, region `eu-west-1`, status `ACTIVE_HEALTHY`, PostgreSQL 17.12.0.010.

- Live applied migration history: **15 migrations**, all named for the older Takiya game/demo-wallet generation.
- Live `public` schema: **9 tables**, all 9 currently report RLS enabled:
  `profiles`, `game_scores`, `demo_wallets`, `demo_coin_transactions`,
  `wallet_balances`, `wallet_transactions`, `takiya_referrals`,
  `takiya_referral_codes`, `game_result_events`.
- Marketplace relations required by this branch are absent, including `products`, `orders`, `order_items`, `payment_records`, `ledger_accounts`, `ledger_transactions`, `ledger_entries`, and `seller_payout_requests`.
- The inspected public RLS policies are owner/participant-scoped SELECT policies, plus own-profile UPDATE and service-role-only game-result event SELECT.
- The inspected public SECURITY DEFINER routines (7) all set an empty search_path. The `anon` role has no EXECUTE privilege on these routines. Authenticated EXECUTE is granted only to the user-facing wallet/referral routines; the admin game-result routine is not executable by authenticated.
- The inspected public table grants show authenticated SELECT only on eight tables; no `anon` table grants were returned.
- This is a read-only catalog and definition inspection, not a full independent penetration test or proof of all role behavior.

**Critical compatibility result:** the connected Supabase project is the legacy Game/Demo Wallet database, not a Marketplace Staging database for this branch. Its 15 applied migration history is incompatible with blindly applying the Marketplace 001–010 migration chain. Do not apply, reset, or overwrite this project. Preserve all existing game/demo-wallet data.

## Owner-approved accounting policy

- `orders.commission_paisa` is Seller NET payable, not Marketplace revenue.
- Partial refunds reverse Seller NET proportionally against original captured gross using cumulative target minus previously posted adjustments.
- The remaining refund portion reverses `marketplace_retained_clearing`, which remains an unclassified liability/clearing balance, not revenue.
- If the seller already withdrew the affected earnings, the Seller Payable debit becomes seller debt. All future Seller NET credits offset the full debt before another payout is allowed.
- Example: captured gross 10,000 paisa, Seller NET 1,000 paisa, refund 400 paisa: Seller NET reversal 40 paisa; retained-clearing reversal 360 paisa.

The policy record is `supabase/ops/refund_accounting_policy_gate.md`. The draft refund SQL is `supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql`.

## Release blockers

1. **Dedicated Marketplace Staging project.** The currently connected live Supabase project is the Game/Demo Wallet database. A separate clean Marketplace Staging project must be identified/created and backed up before Marketplace migrations are considered. No project reset or destructive rebuild is authorized.
2. **Live Marketplace schema rollout.** Payout/refund controls and payout event history are currently only verified in disposable PostgreSQL fixtures; no Marketplace Staging deployment has been performed.
3. **Auth runtime.** Source checks pass, but deployed signup/login/logout/password reset, email delivery, session refresh and recovery completion are not yet evidenced.
4. **Independent security review.** The live catalog inspection is encouraging (RLS on all nine current public tables, empty search_path on seven inspected SECURITY DEFINER functions, no anon EXECUTE/table grants found), but full JWT role/ownership tests and independent function/RLS/grant review remain required.
5. **External browser smoke tests.** Real desktop/mobile user journeys, direct-route refresh, and deployed application behavior are not yet evidenced.
6. **Payment/refund provider integration.** No provider is selected or approved; no checkout, signed webhook, provider-confirmed refund, or payout API is connected. Disclose all costs and obtain explicit approval before any paid service.
7. **Remaining refund commercial decisions.** Eligibility, tax/shipping/discount/provider-fee treatment, entitlement after full/partial refund, multi-seller allocation, and persistent-debt dispute/write-off terms remain unresolved. Do not change the already approved Seller NET proportional reversal and future-earning debt recovery policy.
8. **Financial classification.** Retained-clearing residual remains an unclassified liability/holding balance pending documented accounting classification; no commission rate is selected.

## Safe next sequence

1. Keep the existing game/demo-wallet Supabase project untouched.
2. Identify a separate clean Marketplace Staging project; confirm project identity and backup before any migration.
3. Apply the ten Marketplace migrations only to that dedicated Staging project after review and explicit approval.
4. Run repository staging verification, order/delivery ledger verification and release-gate SQL against that dedicated project.
5. Complete deployed Auth, JWT-role, browser, provider webhook and refund/payout tests.
6. Obtain independent accounting/security review before production release or real-money activity.

**Release decision: NOT RELEASED.** PR #4 remains Draft/Open. CI is green on the current branch head, but 100% release readiness is not achieved while the live Marketplace Staging, runtime, provider, browser and independent-review gates remain open.
