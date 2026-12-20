# TakiyaHub migration and live-database reconciliation

**Status: BLOCKED — do not apply marketplace migrations to the connected Supabase project yet.**

## Repository inventory

The six older SQL files have been preserved, byte-for-byte, under
`supabase/legacy_migrations/` on branch
`fix/quarantine-legacy-migrations`. They are no longer in the active
`supabase/migrations/` directory. The active directory is intended to contain
only the nine reviewed marketplace migrations listed in the README.

This quarantine is based on the connected project's applied migration history:
the history contains nine migrations named
`takiya_hub_core_foundation`,
`takiya_core_privilege_hardening`,
`takiya_wallet_rpc_safe_operations`,
`takiya_referral_codes_secure_rpc`,
`takiya_referral_code_read_own_policy`,
`takiya_auth_bootstrap_and_verified_game_rewards`,
`fix_auth_username_fallback_length`,
`takiya_profile_validation_and_game_audit_index`, and
`takiya_game_audit_access_and_fk_index`. None of the six older marketplace
migration filenames appears in that applied history.

## Live database mismatch

The connected Supabase project is `TakiyaHub`
(`botosranvfrifjfudbtc`). Its current public schema contains the game/demo
wallet tables `profiles`, `game_scores`, `demo_wallets`,
`demo_coin_transactions`, `wallet_balances`, `wallet_transactions`,
`takiya_referrals`, `takiya_referral_codes`, and
`game_result_events`.

Of the marketplace tables checked, only `profiles` exists. The marketplace
tables such as `seller_applications`, `products`, `orders`,
`order_items`, `payment_records`, `ledger_accounts`,
`ledger_transactions`, `ledger_entries`, and `seller_payout_requests`
were not found.

The live project therefore represents the game/demo-wallet database generation,
not the marketplace schema described by this repository's current nine
migrations. This is a project/schema alignment blocker, not merely a filename
problem. Do not apply the nine marketplace migrations on top of this live
schema until the intended product direction and a reviewed baseline/rebuild
strategy are confirmed. Do not drop or overwrite the existing game tables.

## Required next steps

1. Confirm whether this Supabase project is intended to host the marketplace
   described by this repository, or whether a separate clean staging project
   should be used.
2. Preserve the existing game/demo-wallet schema and its data unless the owner
   explicitly approves a separate archival/rebuild plan.
3. Apply the nine marketplace migrations only to a dedicated clean staging
   project first, after backup and review.
4. Run `supabase/tests/staging_verification.sql`,
   `supabase/tests/order_delivery_ledger_verification.sql`, and
   `supabase/tests/release_gate_assertions.sql` against that staging project.
5. Keep real customer payments disabled until payment-provider selection,
   signed webhook verification, refunds, payout controls, reconciliation, and
   independent security review are complete.

## CI behavior

The migration inventory check validates that only the nine reviewed marketplace
migration files are active. Passing this check proves filename inventory only;
it does not prove that PostgreSQL migrations execute or that the live Supabase
project is compatible. Database and browser release checks remain separate.
