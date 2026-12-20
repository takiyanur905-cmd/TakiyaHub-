# TakiyaHub migration and live-database reconciliation

**Status: BLOCKED — the connected Supabase project is the legacy Game/Demo Wallet database, not a Marketplace Staging database. Do not apply Marketplace migrations to it.**

## Repository migration inventory

The six older SQL files have been preserved byte-for-byte under
`supabase/legacy_migrations/` on branch
`fix/quarantine-legacy-migrations`. The active migration directory is intended
to contain only the ten reviewed Marketplace migrations checked by CI.

## Fresh live Supabase identity and migration history

Read-only connector inspection on 2026-12-21 confirmed:

- Project name: `TakiyaHub`
- Project ref: `botosranvfrifjfudbtc`
- Region: `eu-west-1`
- Status: `ACTIVE_HEALTHY`
- PostgreSQL: 17.12.0.010
- Applied migrations: **15**, all from the Takiya game/demo-wallet migration generation.

## Fresh live schema inventory

The live `public` schema contains nine tables, all with RLS enabled:

- `profiles`
- `game_scores`
- `demo_wallets`
- `demo_coin_transactions`
- `wallet_balances`
- `wallet_transactions`
- `takiya_referrals`
- `takiya_referral_codes`
- `game_result_events`

Marketplace relations required by this repository are absent, including
`products`, `orders`, `order_items`, `payment_records`,
`ledger_accounts`, `ledger_transactions`, `ledger_entries`, and
`seller_payout_requests`.

The 15 applied live migrations and nine-table game/demo-wallet schema are not
compatible with blindly applying the Marketplace migration chain 001–010.
**Do not run `db push`, reset, drop, rename, or overwrite this project.**
Preserve all existing game/demo-wallet data.

## Read-only security observations

- All nine current public tables report RLS enabled.
- Inspected public policies are owner/participant-scoped SELECT, own-profile UPDATE,
  and service-role-only game-result event SELECT.
- Seven inspected public SECURITY DEFINER functions all set an empty search_path.
- No anon EXECUTE privilege was found on those seven functions.
- No anon table grants were returned; authenticated table grants observed were SELECT only.
- These catalog observations are not a complete independent penetration test or a substitute for JWT-role runtime tests.

## Required next steps

1. Identify or create a **separate clean Marketplace Staging project**. Do not repurpose the legacy Game/Demo Wallet project.
2. Confirm the dedicated project's exact ref, owner, region, backup and empty/expected migration history.
3. Review the ten Marketplace migrations and apply them only to that dedicated Staging project after explicit approval.
4. Run `supabase/tests/staging_verification.sql`,
   `supabase/tests/order_delivery_ledger_verification.sql`, and
   `supabase/tests/release_gate_assertions.sql` against the dedicated Staging project.
5. Run Auth, customer/seller/admin JWT, browser, provider webhook, refund and payout tests.
6. Keep real customer payments disabled until provider selection, signed webhook verification, refund/payout controls, reconciliation, and independent security review are complete.

## CI and test limits

GitHub Actions Run `50690120141` passed all six jobs on current branch head
`3537a991d515942f559d9bfec97a12f2cab2bedb`. CI includes disposable PostgreSQL
migration, payout, refund, Seller NET, debt recovery and concurrency tests.
Passing CI does not prove live Supabase compatibility or real provider/Auth/browser behavior.

