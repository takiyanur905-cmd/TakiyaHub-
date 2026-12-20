# TakiyaHub payout ledger and access audit

Date: 2026-12-20
Environment: TakiyaHub-Staging (`gfayftyjrbpxnajxtcve`) only
Mode: Read-only inspection. No database changes were applied.

## Verified findings

1. `request_seller_payout` is SECURITY DEFINER, requires an authenticated user, checks approved seller verification, serializes per-seller requests with a row lock, subtracts approved commission adjustments and outstanding/paid payouts, and uses an idempotency key. This is a useful baseline, but it has not been runtime-tested with concurrent seller sessions.
2. `admin_review_payout` allows finance admins to approve/reject/mark paid and requires proof for paid. The same reviewer can approve and then mark paid; a two-person separation-of-duties check is absent.
3. `admin_review_payout` updates payout status and review history, but its inspected function body does not post a journal entry and does not update the associated seller commission status. Reconciliation between payout, commission and ledger therefore remains unproven.
4. `post_journal_entry` is SECURITY DEFINER and has no internal caller authorization check in its function body. Current ACL inspection shows EXECUTE is false for anon and authenticated and true for service_role only. Keep it restricted; do not grant it to browser roles.
5. Table grants for `payouts`, `payout_reviews`, `commissions`, and `commission_adjustments` include broad privileges for anon/authenticated, while RLS currently has read policies only for intended seller/finance access and no direct write policies in the inspected tables. This means RLS currently blocks many direct operations, but unnecessary table-level grants remain and should be reviewed with full policy/endpoint dependency analysis before revoking.
6. `journal_entries`, `journal_lines`, and `ledger_accounts` have no policies in the inspected `pg_policies` output. Their grants were limited to postgres/service_role in the inspected table-grant output, so they are not directly exposed to anon/authenticated through those grants.

## Required next work before enabling real payouts

- Validate a two-reviewer approval-to-paid flow with two distinct finance-admin test accounts.
- Design and test idempotent journal posting for paid payouts, including balanced debit/credit lines and a unique payout source key.
- Reconcile payout totals against approved commissions, refund adjustments, reserved payouts and paid payouts.
- Verify whether commission status should be transitioned to paid, or whether payout records are the sole settlement ledger; document one authoritative accounting model.
- Tighten table grants only after checking all RPCs, server routes, triggers, RLS policies and service-role dependencies.
- Add seller payout destination ownership/verification workflow. Store sensitive destination details securely; do not use the customer collection number as a seller payout account.
- Run concurrency, duplicate request, insufficient balance, refund-after-request, duplicate paid, unauthorized role and proof-validation tests.

## Release decision

**Not ready for live seller payouts.** No payment provider is configured, no live transfer was attempted, and no schema or function was changed during this audit. Do not apply the draft two-person-review SQL patch until it is reconciled with the exact migrations and tested in an isolated staging test setup.
