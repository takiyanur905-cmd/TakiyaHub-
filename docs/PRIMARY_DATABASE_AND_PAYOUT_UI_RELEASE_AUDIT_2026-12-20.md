> **Superseded for current-state decisions:** See [CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md](CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md). This document records an earlier snapshot and predates the current primary Marketplace migration state. Do not use its former primary-schema or migration-status statements as current facts.

# TakiyaHub release audit — primary DB and payout UI contract — 2026-12-20

## Read-only checks completed
- Queried the connected primary TakiyaHub database (`botosranvfrifjfudbtc`) using SELECT-only catalog queries.
- Read the applied migration history from primary.
- Re-read the current `main` frontend payout workflow and migration `20261220000900_seller_payout_requests.sql`.
- Re-read the TakiyaHub-Staging security advisor.

## Confirmed primary database state
The primary project's public schema currently contains these 9 base tables:
`demo_coin_transactions`, `demo_wallets`, `game_result_events`, `game_scores`, `profiles`, `takiya_referral_codes`, `takiya_referrals`, `wallet_balances`, `wallet_transactions`.

Its applied migration history contains 15 TakiyaHub game/wallet/referral migrations. It does not contain the marketplace tables expected by the current frontend, including `products`, `seller_applications`, `orders`, `order_items`, `seller_payout_requests`, and `order_status_events`.

This is a confirmed integration blocker: the current production/primary Supabase project is not the database backing the current marketplace frontend.

## Confirmed frontend configuration state
The committed `config.js` has empty `supabaseUrl` and `supabaseAnonKey`. The app intentionally refuses to load its real catalog when these are empty. No secret/service-role key was found in the inspected frontend source.

## Payout source review
Frontend calls:
- `request_seller_payout({p_amount_minor, p_seller_note})`
- `cancel_seller_payout_request({p_request_id})`
- `admin_review_seller_payout({p_request_id, p_action, p_admin_note, p_transfer_reference})`

Migration 009 defines these matching RPC parameter names and types. The UI labels `mark_paid` as confirmation that an external transfer was sent; the SQL does not initiate a transfer and requires a transfer reference before posting the ledger settlement.

### Important separation-of-duties gap
The current SQL lets any user passing `is_admin()` approve a request and later mark the same request paid. It does not enforce a different approver and settlement confirmer. This conflicts with the previously documented two-person review control. Do not treat the payout workflow as production-ready until the rule is implemented and tested with two distinct finance/admin identities. The earlier two-person patch remains draft-only and must be reconciled with the canonical migration before use.

## Staging security state
A fresh advisor read reports 32 authenticated-callable SECURITY DEFINER warnings and 4 RLS-enabled/no-policy INFO findings (`journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`). These findings require function-by-function ACL/body review; blanket revocation could break legitimate guarded RPCs. The no-policy findings must be interpreted together with table grants.

## Safe next sequence
1. Keep primary and staging unchanged.
2. Choose a fresh isolated validation project, rather than repurposing either existing project.
3. Apply migrations 001–009 only to that isolated project after review.
4. Validate every frontend RPC, table column, status value, and Storage bucket against the isolated schema.
5. Add and test two-person payout approval/settlement separation.
6. Complete signed-in role-negative tests and browser lifecycle tests.
7. Only after all gates pass, prepare a production migration and rollback plan.

## Not performed
No database writes, DDL, migration applications, role/user creation, config edits, deployments, payments, payouts, provider setup, paid purchases, or new external authorizations were performed.
