# TakiyaHub migration and live-database reconciliation

**Status: BLOCKED — do not apply marketplace migrations to the connected Supabase project yet.**

## Repository inventory

The six older SQL files have been preserved, byte-for-byte, under
`supabase/legacy_migrations/` on branch
`fix/quarantine-legacy-migrations`. They are no longer in the active
`supabase/migrations/` directory. The active directory is intended to contain
only the ten reviewed marketplace migrations listed in the README and checked by CI.

## Live applied migration history

A historical read-only check of the connected Supabase project
`TakiyaHub` (`botosranvfrifjfudbtc`) on 2026-12-20 returned **15 applied
migrations**. This is a point-in-time observation; re-check migration history
before any future migration or deployment.

## Historical live database mismatch

The historical inspection found nine game/demo-wallet tables:
`profiles`, `game_scores`, `demo_wallets`,
`demo_coin_transactions`, `wallet_balances`, `wallet_transactions`,
`takiya_referrals`, `takiya_referral_codes`, and `game_result_events`.
All nine reported RLS enabled at that inspection time.

Of the Marketplace tables checked, only `profiles` existed. Marketplace
tables such as `seller_applications`, `products`, `orders`,
`order_items`, `payment_records`, `ledger_accounts`,
`ledger_transactions`, `ledger_entries`, and `seller_payout_requests`
were not found.

This historical project represented the game/demo-wallet database generation,
not the Marketplace schema described by this repository. The current Supabase
connector read attempt returned a permission error, so this historical finding
must not be treated as a fresh verification of the current project.

## Required next steps

1. Confirm the intended Marketplace Staging project identity and whether it is separate from the game/demo-wallet project.
2. Preserve existing game/demo-wallet schema and data unless the owner explicitly approves a separate archival/rebuild plan.
3. Apply the ten Marketplace migrations only to a dedicated clean Staging project first, after backup and review.
4. Run `supabase/tests/staging_verification.sql`,
   `supabase/tests/order_delivery_ledger_verification.sql`, and
   `supabase/tests/release_gate_assertions.sql` against that Staging project.
5. Keep real customer payments disabled until provider selection, signed webhook verification, refunds, payout controls, reconciliation, and independent security review are complete.

## CI behavior and test limits

The migration inventory check validates that only the ten reviewed Marketplace
migration files are active. Passing this check proves filename inventory only;
it does not prove that PostgreSQL migrations are safe for a live project or
that the live Supabase project is compatible.

Run #704 passed all six CI jobs on commit
`6cb73705525b23dc16aeb015e60782ef7105ddb6`, including disposable PostgreSQL
migration, payout, refund and Seller NET tests. These tests do not replace
actual customer/seller/admin JWT tests, provider webhook tests, browser journeys,
or independent financial/security review.

