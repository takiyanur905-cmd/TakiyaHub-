# Live Supabase Advisor Snapshot — 2026-12-21

## Scope

Read-only Supabase Advisor checks for Security, Performance, and Health on both currently active TakiyaHub projects. No live database changes were made.

## Snapshot

| Project | Security findings | Performance findings | Health findings |
|---|---:|---:|---:|
| TakiyaHub (`botosranvfrifjfudbtc`) | 5 warnings | 4 informational unused-index findings | 0 |
| TakiyaHub-Staging (`gfayftyjrbpxnajxtcve`) | 36 findings total: 4 RLS-no-policy informational + 32 SECURITY DEFINER warnings | 54 informational unused-index findings | 0 |

## TakiyaHub (legacy project)

Five authenticated-callable SECURITY DEFINER functions are flagged:

- `apply_takiyahub_referral_code(text)`
- `convert_takiyahub_rewards(bigint, uuid)`
- `ensure_takiyahub_referral_code()`
- `ensure_takiyahub_wallet()`
- `transfer_takiyahub_cash_demo(uuid, numeric, uuid)`

The previous static function review found identity binding/ownership checks in these functions. The Advisor warning is about callable SECURITY DEFINER exposure, not proof of an authorization bypass. Keep the functions unchanged until their intended API use and live role tests are reviewed.

Four unused-index INFO findings were returned: `wallet_transactions_recipient_created_idx`, `takiya_referrals_referrer_created_idx`, `game_result_events_game_score_id_idx`, and `game_result_events_user_created_idx`. Do not drop without query workload and retention review.

## TakiyaHub-Staging

### SECURITY DEFINER warnings

The Advisor flags 32 SECURITY DEFINER functions callable by authenticated users. The prior static review catalogued all 32, including admin/finance functions and user/seller commerce functions, and found role/identity guard patterns. This is not a runtime authorization test. In particular, verify with separate customer, seller, support/admin, finance-admin, and super-admin identities before release.

Reference: `docs/STAGING_SECURITY_DEFINER_RPC_AUTHORIZATION_MATRIX_2026-12-21.md`.

### RLS enabled with no direct policies

Four tables have RLS enabled but no policies:

- `journal_entries`
- `journal_lines`
- `ledger_accounts`
- `user_roles`

This can be a deliberate deny-by-default design when access is intended only through carefully guarded SECURITY DEFINER RPCs. Do not add broad policies to silence the Advisor. First map every frontend/RPC dependency and verify the intended role access.

### Unused indexes

The Advisor reports 54 unused-index INFO findings. These are not security issues and are not automatically safe to remove. Staging is newly created/low-traffic; indexes may simply not yet have representative workload. Preserve them pending query-plan and workload review.

## Health

Both projects returned zero Health Advisor findings in this snapshot.

## Release interpretation

- Advisor warnings are signals for review, not proof of exploitable vulnerabilities.
- No grant, function, RLS, or index changes were made.
- No direct-policy changes should be made on the four ledger/role tables without a documented access model.
- Keep payout settlement and digital transfer disabled until live role/browser tests and schema reconciliation pass.
