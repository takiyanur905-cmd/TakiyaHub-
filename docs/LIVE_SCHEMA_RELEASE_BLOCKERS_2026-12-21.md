> **Superseded for current-state decisions:** See [CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md](CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md). This document records an earlier snapshot and predates the current primary Marketplace migration state. Do not use its former primary-schema or migration-status statements as current facts.

# TakiyaHub Live Schema Release Blockers — 2026-12-21

## Scope and safety

This is a read-only inventory and release-planning note. No live SQL, migration, grants, RLS policy, function, Storage, Auth, payment, payout, or refund changes were made while preparing it.

## Current Supabase projects

The connected Supabase project inventory currently returns exactly two active healthy projects in organization `bnkspqknyzdvkgbqiduf` (region `eu-west-1`):

| Project | Ref | Status | Observed database |
|---|---|---|---|
| TakiyaHub | `botosranvfrifjfudbtc` | ACTIVE_HEALTHY | PostgreSQL 17.12.0.010 |
| TakiyaHub-Staging | `gfayftyjrbpxnajxtcve` | ACTIVE_HEALTHY | PostgreSQL 17.12.0.010 |

The old `takiya-win` project is not present in this current inventory. This observation does not prove it was deleted; its deletion status remains unverified. Do not create a third project on the assumption that a Free-plan slot is available.

## Primary project is not a Marketplace target

A fresh verbose public-table inventory of `TakiyaHub` shows the legacy game/wallet/referral schema, including `profiles.username`, `game_scores`, `demo_wallets`, `demo_coin_transactions`, `wallet_balances`, and referral tables. It does not expose the Marketplace schema contract required by the current frontend.

**Release decision:** do not apply Marketplace migrations 001–010 to this project. The existing schema is unrelated and migration collision risk is material.

## Staging project is Marketplace-shaped but not canonical-main compatible

A fresh verbose public-table inventory of `TakiyaHub-Staging` confirms a Marketplace-oriented schema with `profiles.display_name/phone`, a separate `user_roles` table, `orders` using `seller_id` and `*_paisa` amounts, and the Staging-specific product/payout/ledger naming documented in the existing crosswalk.

Known contract differences requiring an explicit forward-only reconciliation include:

- Staging `digital_products` versus current main frontend/migrations expecting `products`.
- Staging `payouts` versus main expecting `seller_payout_requests`.
- Staging `profiles.display_name/phone` plus `user_roles` versus main expecting `profiles.role` and `is_active`.
- Staging `*_paisa` accounting columns versus main `*_minor` naming.
- Staging ledger tables `ledger_accounts / journal_entries / journal_lines` versus main `ledger_accounts / ledger_transactions / ledger_entries`.
- Staging `orders` is single-seller shaped; current main supports order items and multi-seller allocation. Do not fabricate `order_items` from Staging JSON metadata.
- Staging's current finance role model is more granular than main's `customer/seller/admin` enum. Generic `admin` must not silently inherit finance privileges.

The Staging project has existing business tables and triggers. Any future reconciliation must preserve immutable journal invariants, balance guards, and commission/refund triggers. Do not rename/drop tables or columns as a shortcut.

## Financial release blockers

The previous live static review found these blockers, still applicable until re-tested after a controlled migration:

1. Seller payable lifecycle is incomplete in Staging: payment approval does not post seller payable; payout settlement does not post the full payable-clearing journal.
2. Live Staging payout/refund completion does not consistently enforce distinct-actor maker-checker separation.
3. The live Staging partial-refund commission adjustment logic had a cumulative-delta defect. The corrected behavior has passed disposable PostgreSQL regression tests, but is not deployed to live Staging.
4. No canonical payment/payout provider or production webhook credentials are configured.
5. The frontend currently keeps `PAYOUT_SETTLEMENT_ENABLED=false` and `DIGITAL_FILE_TRANSFER_ENABLED=false`; keep both disabled.
6. Digital delivery remains blocked pending runtime tests with real customer/seller identities, restricted CORS to the canonical frontend origin, and a Storage MIME allowlist.

## Verification completed in CI

GitHub Actions runs `50670463854` and `50670479855` both completed with all five jobs successful. Coverage includes static checks, migration release checks, isolated payout maker-checker tests, full migrations 001–010 in disposable PostgreSQL, payment earning recognition, partial-refund cumulative-delta regression, Staging-shaped payout/refund tests, and concurrent settlement races.

These are disposable-database CI results. They do not certify the live Supabase projects, live Auth identities, browser workflows, Storage, or an external payment provider.

## Required next sequence

1. Freeze the canonical schema decision: either adopt a fully reconciled main contract or maintain Staging's existing schema and build a reviewed forward migration. No destructive rename/drop.
2. Produce a complete table/column/constraint/trigger/RPC/role crosswalk and map every current frontend query to the target contract.
3. Resolve finance authorization: separate super-admin, finance-admin, seller-admin, and support roles with explicit grants and function guards.
4. Complete seller payable accounting from verified payment approval through payout settlement, including balanced journals and idempotency.
5. Finalize refund policy (commission reversal, prior seller payouts, negative balances, reviewer/completer separation) before enabling refund completion.
6. Complete browser tests with separately authenticated customer, seller, finance admin A, and finance admin B accounts.
7. Test private digital delivery with real ownership/expiry/download limits, restricted CORS, and allowed MIME types.
8. Only after the above, review and authorize any live migration. Keep all money movement and digital file transfer disabled until the relevant provider and runtime gates pass.

## Release status

**Not production-ready.** CI disposable-database gates are green, but live schema reconciliation, live identity/browser acceptance, payment provider verification, and Storage runtime acceptance remain outstanding.
