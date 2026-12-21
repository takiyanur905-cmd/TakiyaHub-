> **Superseded for current-state decisions:** See [CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md](CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md). This document records an earlier snapshot and predates the current primary Marketplace migration state. Do not use its former primary-schema or migration-status statements as current facts.

# Live Supabase SECURITY DEFINER review

Date: 2026-12-20
Project: TakiyaHub (`botosranvfrifjfudbtc`)
Method: read-only catalog query plus Supabase Security Advisor. No function, grant, policy, or data was changed.

## Result

Supabase Security Advisor reports five warnings because authenticated users can execute five `SECURITY DEFINER` functions in the exposed `public` schema. This warning is not by itself proof of an exploit. These functions are designed as narrow authenticated-user RPCs. Source inspection found:

- All six inspected SECURITY DEFINER functions have an explicitly empty `search_path` (`SET search_path TO ''`).
- All six are owned by `postgres`.
- All six deny `anon` EXECUTE.
- Five user-scoped RPCs grant `authenticated` EXECUTE and derive the actor from `auth.uid()`; none accepts a caller-supplied sender/user identity for its own-account mutation.
- `admin_record_takiyahub_game_result` denies both `anon` and `authenticated`; its privileged call is service-role/backend-only.
- The five warnings are therefore expected advisor findings for intentionally exposed, authenticated SECURITY DEFINER RPCs. Keep them visible for independent review; do not silence them by broad revocation without considering application behavior.

## Per-function review

| Function | EXECUTE: anon | EXECUTE: authenticated | Source-level boundary observed |
|---|---:|---:|---|
| `apply_takiyahub_referral_code(text)` | No | Yes | Requires `auth.uid()`, rejects anonymous JWTs, validates code format, prevents self-referral, inserts only the caller as referred user, one referral per referred user. |
| `convert_takiyahub_rewards(bigint,uuid)` | No | Yes | Uses `auth.uid()`; rejects anonymous users; validates positive multiple-of-10 amount and request key; idempotency advisory lock; conditional balance debit prevents overdraft. |
| `ensure_takiyahub_referral_code()` | No | Yes | Uses `auth.uid()`; rejects anonymous users; creates/returns only caller's referral code. |
| `ensure_takiyahub_wallet()` | No | Yes | Uses `auth.uid()`; rejects anonymous users; creates/returns only caller's own wallet balance. |
| `transfer_takiyahub_cash_demo(uuid,numeric,uuid)` | No | Yes | Uses `auth.uid()` as sender; rejects anonymous users and self-transfer; validates amount/key; locks idempotency key; locks both wallet rows in sorted order; conditional sender debit prevents overdraft. |
| `admin_record_takiyahub_game_result(uuid,text,integer,bigint,uuid)` | No | No | Backend/service-role-only; validates game type, score and reward; idempotency lock and event replay check; writes score/reward/event atomically. |

## Required independent tests still outstanding

Source inspection is not a replacement for controlled JWT and concurrency tests. Before declaring the wallet/referral feature release-ready, run against isolated staging:

1. Anonymous request to each of the five user RPCs must fail.
2. Authenticated caller must not be able to mutate or read another user's wallet/referral state by changing arguments.
3. Repeat each idempotency key with identical arguments; verify exactly one mutation and stable response.
4. Reuse an idempotency key with changed arguments; verify rejection.
5. Concurrent transfers from the same sender must not overdraw.
6. Concurrent transfers in opposite directions must complete without deadlock or inconsistent balances.
7. Concurrent reward conversions must not overdraw reward points.
8. Referral code self-referral, duplicate referral, invalid code, and anonymous-account cases must reject or return the documented result.
9. Confirm service-role-only game-result RPC is not executable by anon/authenticated and is called only by a trusted backend.
10. Inspect audit rows and wallet balances after every test; confirm transaction atomicity.

## Operational conclusion

- Do not change grants merely to make the five warnings disappear.
- Keep `search_path` empty and retain schema-qualified object references.
- Do not expose `admin_record_takiyahub_game_result` to browser roles.
- Live project currently has zero rows in the reviewed public tables and no Auth users, so real user lifecycle, JWT isolation, and concurrency have not been tested.
- This review covers the existing game/demo-wallet schema only. It does not unblock or apply the separate marketplace migrations.
- Marketplace payments, real-money wallet operations, and external payouts remain disabled/unimplemented.

**Status: source-level review complete; independent staging authorization/concurrency tests pending.**
