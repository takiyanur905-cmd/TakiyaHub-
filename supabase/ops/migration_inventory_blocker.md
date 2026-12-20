# TakiyaHub migration and live-database reconciliation

**Status: BLOCKED — do not apply marketplace migrations to the connected Supabase project yet.**

## Repository inventory

The six older SQL files have been preserved, byte-for-byte, under
`supabase/legacy_migrations/` on branch
`fix/quarantine-legacy-migrations`. They are no longer in the active
`supabase/migrations/` directory. The active directory is intended to contain
only the nine reviewed marketplace migrations listed in the README.

## Live applied migration history

A fresh read-only check of the connected Supabase project
`TakiyaHub` (`botosranvfrifjfudbtc`) on 2026-12-20 returned **15 applied
migrations**, not the nine listed in the earlier version of this document:

- `takiya_hub_core_foundation`
- `takiya_core_privilege_hardening`
- `takiya_wallet_rpc_safe_operations`
- `takiya_referral_codes_secure_rpc`
- `takiya_referral_code_read_own_policy`
- `takiya_auth_bootstrap_and_verified_game_rewards`
- `fix_auth_username_fallback_length`
- `takiya_profile_validation_and_game_audit_index`
- `takiya_game_audit_access_and_fk_index`
- `block_anonymous_wallet_referral_rpcs`
- `restrict_anonymous_referral_code_reads`
- `profile_username_updated_at_trigger`
- `harden_username_signup_race_fallback`
- `restrict_future_postgres_public_object_grants`
- `enforce_wallet_transaction_shape`

This is a point-in-time observation; re-check migration history before any
future migration or deployment.

## Live database mismatch

The current public schema contains nine game/demo-wallet tables:
`profiles`, `game_scores`, `demo_wallets`,
`demo_coin_transactions`, `wallet_balances`, `wallet_transactions`,
`takiya_referrals`, `takiya_referral_codes`, and
`game_result_events`. All nine currently report RLS enabled.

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

## CI behavior and test limits

The migration inventory check validates that only the nine reviewed marketplace
migration files are active. Passing this check proves filename inventory only;
it does not prove that PostgreSQL migrations execute or that the live Supabase
project is compatible.

The current staging verification and order/delivery SQL files are primarily
inspection queries and manual JWT-based test checklists, not self-running
end-to-end test suites. The release-gate SQL contains automated catalog and
privilege assertions, but it must run only after the marketplace migrations
have been applied to a dedicated staging project. It does not replace actual
customer/seller/admin JWT tests, concurrency tests, payment-provider webhook
tests, browser journeys, or independent financial-security review.

The latest inspected main-branch workflow run for the Frontend/API audit commit
(run 136, commit `6dabcbc4da54e8006b6ad17aa6a51a3be910b817`) passed both
`static-checks` and `migration-release-gate`. The static job checked JavaScript
syntax and frontend DOM references; the migration job verified the reviewed
migration inventory. Neither job executed the marketplace database migrations
or the manual role-based test cases above. Database and browser release checks
remain separate.
