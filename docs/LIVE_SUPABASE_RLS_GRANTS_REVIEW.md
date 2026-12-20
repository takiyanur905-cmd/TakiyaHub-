# Live RLS and table-grant review

Date: 2026-12-20
Project: TakiyaHub (`botosranvfrifjfudbtc`)
Method: read-only inspection of `pg_policies`, `information_schema.role_table_grants`, and Auth user count.

## Verified results

- All nine current public tables have RLS enabled.
- Ten policies were returned across the public schema.
- The policies grant authenticated users read access only to their own profile, game scores, demo wallet, demo coin transactions, wallet balances, referral code and referrals they referred; wallet transaction history is visible only to sender or recipient.
- `profiles` has own-row SELECT and UPDATE policies. The current grant inventory shows SELECT at table level for authenticated users; username is the only separately observed column-level UPDATE grant from the previous privilege audit.
- The current table-grant inventory for `authenticated` contains SELECT only on eight tables; there are no table-level INSERT, UPDATE or DELETE grants.
- No table grants were returned for `anon`.
- Current Auth user count is zero.

## Policy matrix

| Table | Authenticated policy | Scope |
|---|---|---|
| profiles | SELECT, UPDATE | Own row only; UPDATE check also requires own id |
| game_scores | SELECT | Own rows |
| demo_wallets | SELECT | Own wallet |
| demo_coin_transactions | SELECT | Own transactions |
| wallet_balances | SELECT | Own balance |
| wallet_transactions | SELECT | Sender or recipient |
| takiya_referral_codes | SELECT | Own referral code |
| takiya_referrals | SELECT | Rows where caller is referrer |
| game_result_events | SELECT | service_role only |

## Assessment

The observed grant and RLS pattern is consistent with a design where browser users read only their own records and all balance mutations are routed through narrowly scoped RPCs. This is safer than granting direct table writes to the browser.

This is a catalog-level review, not a proof against every possible policy bypass. It does not test effective permissions under real JWTs, service-role exposure, or application UI behavior. The Auth user count of zero means cross-account isolation and actual RLS behavior remain unverified in practice.

## Staging release-gate tests

Use two ordinary test users (A and B) and one admin test user only in an isolated staging project:

1. A must not SELECT B's profile, score, wallet, referral code or transactions.
2. A must not UPDATE B's profile or any wallet/balance table directly.
3. A and B must each see a wallet transaction only when they are sender or recipient.
4. Anonymous role must not read any private table or execute user RPCs.
5. A may transfer demo cash to B through the RPC; verify both balances and one transaction row.
6. Repeat the same request key and payload; verify no duplicate transfer.
7. Reuse the key with a different recipient or amount; verify rejection.
8. Run concurrent A-to-B and B-to-A transfers, then concurrent outgoing transfers from A; verify no deadlock, negative balance, or duplicate ledger row.
9. Verify that authenticated and anon roles cannot call the service-only game-result RPC.
10. Verify that only a trusted backend can submit a game result and that idempotent retries do not duplicate rewards.

Do not create synthetic users or alter live balances in the production project merely to make this checklist pass.

## Release decision

**Catalog review complete; live behavioral tests blocked by zero Auth users.** No RLS policy, grant, user, wallet, transaction, migration, or project setting was changed. Marketplace migrations and payment/payout workflows remain separate blockers.
