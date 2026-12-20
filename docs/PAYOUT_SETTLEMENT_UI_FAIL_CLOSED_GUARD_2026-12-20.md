# Payout settlement UI fail-closed guard — 2026-12-20

## Change
The admin UI now keeps external payout settlement recording disabled by default through `PAYOUT_SETTLEMENT_ENABLED = false`.

When a payout is approved, the UI explains that recording a completed transfer is unavailable until the database's two-person maker-checker controls are active and the Release Gate has passed. The click handler independently rejects any `mark_paid` action while the flag is false, so hiding the button alone is not the only guard.

The action label, when deliberately enabled after the release criteria are met, says that it records an externally completed payment; it does not imply that the website sends money.

## Why this is necessary
- Active migration 009 allows the same admin actor to approve and mark a payout paid.
- The maker-checker SQL remains a draft and has not been applied or validated in PostgreSQL.
- The live primary and staging schemas do not match the main frontend contract.
- A frontend guard is only a temporary fail-closed safeguard. Database RPC authorization, actor attribution, constraints, ledger checks, and isolated runtime tests remain mandatory.

## Re-enable criteria
Do not change the flag to `true` until all are true:
1. The canonical database schema is selected and reconciled.
2. The maker-checker migration has passed isolated PostgreSQL parse/apply and legacy-row validation.
3. Finance A cannot settle their own approval; Finance B can record one independently verified external transfer.
4. Concurrent/replay attempts produce one settlement and one balanced journal.
5. The SQL Release Gate and authenticated browser lifecycle tests pass.

## Verification
CI runs `scripts/check-payout-ui-settlement-guard.js` to assert the default-off flag, guarded click handler, and user-facing explanation. This source check does not prove the database security controls or live browser behavior.

No database, payment provider, payout, or production setting was changed.
