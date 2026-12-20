# Live Supabase compatibility and activation gate — 2026-12-20

## Verified current CI

GitHub Actions run 50661336353 (run #440), commit 8051a45c5a325f8e59e60cd8025bb5d9c4f02912, completed successfully in all four jobs:
- static-checks: success
- migration-release-gate: success
- full-schema-postgres-release-gate: success
- payout-maker-checker-postgres-test: success

The full-schema job bootstrapped disposable Auth/Storage catalog stubs, applied migrations 001–010 in order, ran the read-only legacy payout preflight, applied the maker-checker migration, and passed full database Release Gate assertions, payout lifecycle/RLS checks, and concurrent settlement race checks. The maker-checker job also passed its two-admin lifecycle/RLS and concurrent settlement tests. Static checks include the auth lifecycle source contract, but explicitly do not prove real email delivery, sessions, recovery, or browser behavior. This is CI/disposable PostgreSQL evidence only, not a live Supabase or browser test.

## Read-only live project inventory

A read-only Supabase inventory on 2026-12-20 returned:
- Primary project `botosranvfrifjfudbtc`, TakiyaHub, ACTIVE_HEALTHY, region eu-west-1. It contains the game/wallet/referral schema (profiles, game_scores, demo_wallets, demo_coin_transactions, wallet_balances, wallet_transactions, referral tables). Its migration history contains 15 game/platform migrations. It does not expose the marketplace table contract expected by the current main frontend.
- Staging project `gfayftyjrbpxnajxtcve`, TakiyaHub-Staging, ACTIVE_HEALTHY, region eu-west-1. It contains a marketplace schema generation with roles, orders, payouts, digital_products/digital_product_deliveries, and related accounting tables. Its migration history contains a separate 39-migration schema generation. Its names and data contracts differ from the main frontend/current main migrations, including `payouts` rather than `seller_payout_requests`, `digital_products` rather than `products`, and paisa-based accounting rather than the main branch's minor-unit contract.
- A subsequent read-only `list_projects` inventory returned only the two active projects above; `takiya-win` was not returned. This does not by itself prove permanent deletion, so its deletion status remains unverified.

No SQL was executed against either live project. No migrations were applied. No data was changed. The latest project inventory still shows exactly two active projects: TakiyaHub and TakiyaHub-Staging.

## Compatibility decision

**Do not apply main-branch migrations 001–010 to either existing project.**
- Applying the marketplace migration sequence to Primary would be an unsafe schema-generation collision with the game/wallet project.
- Applying it to Staging without a formal reconciliation would create a third overlapping contract, because Staging is already on a different marketplace generation.
- The frontend's public `config.js` currently has empty Supabase URL and publishable key, so the deployed browser app is not connected to a canonical compatible database.

The next engineering step is not a blind migration. It is a deliberate schema reconciliation: choose a canonical schema generation, map every frontend table/RPC/enum/Storage contract, prepare forward-only migrations and data-preservation plan, and test the result in an isolated environment before production.

## Remaining owner/provider-dependent gates

1. Confirm which project is intended to be canonical for the current TakiyaHub marketplace. Do not assume the Primary game project or Staging marketplace generation is the intended target.
2. Provide/configure a canonical test project's public URL and publishable key in the deployment environment. Never use a service-role/secret key in browser configuration.
3. Browser tests require two controlled Admin accounts and separate customer/seller test accounts. No passwords, OTPs, tokens, or private keys should be sent in chat.
4. Provider eligibility cannot be approved by source code. The business owner must obtain written confirmation and complete KYC/onboarding. No provider credentials or payout account are configured.
5. Keep payout settlement disabled until a selected provider's server-side integration, signed webhook verification, idempotency/reconciliation, two-person authorization, and sandbox tests pass.

## No activation

No live migrations, browser tests, payment-provider onboarding, paid services, or money movement were performed. The payout UI remains fail-closed. Overall activation is not approved.
