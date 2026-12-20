# Legacy payout actor-attribution evidence matrix — 2026-12-20

## Purpose and boundary

This is a source-derived decision aid for the draft maker-checker migration. It compares the active migration 009 behaviour with the new actor fields in `supabase/ops/drafts/main_schema_payout_maker_checker_010_draft.sql`.

No database was queried or changed. No historical row values were inspected. The matrix describes what the old RPC records by status; it is not proof about any actual row.

## What migration 009 records

The active `admin_review_seller_payout` RPC writes `reviewed_by` and `reviewed_at` when a request is approved. It writes those same fields when rejected. On `mark_paid`, it writes `reviewed_by=auth.uid()` again and sets `reviewed_at=coalesce(reviewed_at,now())`; therefore a previously stored approver can be overwritten by the settlement actor. The old schema has `paid_at` and `transfer_reference`, but no separate approver and payer IDs.

## Status-by-status evidence

| Legacy status | Fields available in migration 009 | What can be mapped without guessing | What remains unknown / required action |
|---|---|---|---|
| `requested` | status, seller, amount, created/updated times; normally no review actor | No approval, rejection, or payer attribution should be added | Check for unexpected review/settlement metadata; leave ordinary requests pending |
| `cancelled` | status and request metadata | No approval, rejection, or payer attribution should be added | Check for unexpected review/settlement metadata; preserve cancellation history |
| `approved` | `reviewed_by`, `reviewed_at` from the approval branch | These fields can be candidates for `approved_by`, `approved_at` only after row-level evidence confirms the row reached approved through the old RPC and values are present | Owner-approved, evidence-backed mapping; no blanket assumption if data provenance differs |
| `rejected` | `reviewed_by`, `reviewed_at`, `admin_note` | Reviewer/time and a rejection reason may be candidates for `rejected_by`, `rejected_at`, `rejection_reason` if the note meets the new minimum and provenance is verified | Missing/short reason or incomplete actor/time needs explicit disposition; do not fabricate |
| `paid` | `reviewed_by` may have been overwritten by the actor who marked paid; `paid_at`, `transfer_reference` | `reviewed_by` is a candidate for `paid_by` only if the old paid transition and its provenance are verified | The original approver is not recoverable from the old row after overwrite. A separate trustworthy approval record is required to populate `approved_by`; otherwise preserve as legacy with attribution unknown |

## Important distinction for paid history

A paid row is a historical completed settlement, not an unpaid request that can safely be cancelled or recreated. Do not change its status, reverse its ledger, or issue a second payout merely to satisfy the new maker-checker columns. The new constraint must distinguish legacy historical rows with genuinely unavailable attribution from new payouts, while still requiring a recorded approver and a different payer for every payout settled after maker-checker activation.

Any grandfathering mechanism must be narrowly scoped to a reviewed, immutable set of pre-activation rows (for example, a one-time migration marker plus an audit record), and must not create a general path for new rows to bypass maker-checker. The exact mechanism needs independent SQL review and an owner-approved disposition list before it is written into an active migration.

## Required preflight and disposition sequence

1. Build a disposable database from the exact reviewed migrations 001–009.
2. Run the existing SELECT-only `supabase/ops/payout_legacy_read_only_preflight.sql` there; record aggregate counts and the complete list of relevant row IDs in a protected review process.
3. Compare each legacy row with trusted historical evidence (old audit logs, provider receipts, or other independently verifiable records). Do not treat a populated `reviewed_by` field on a paid row as proof of both actors.
4. Classify each row as truthfully mappable, historical attribution unavailable, or inconsistent/needs investigation.
5. Obtain owner approval for the disposition and the exact row set. Never manufacture actor IDs, timestamps, transfer references, or reasons.
6. Only then revise the draft constraints and migration so new payouts are always maker-checker protected and legacy exceptions are explicit, immutable, and non-reusable.
7. Run SQL parse/apply, constraint, RLS, trigger, rollback, and two-admin concurrency tests in the disposable database. No live database is a test target.

## Current conclusion

The current draft is correctly fail-closed but its blanket validation can block when legacy approved/paid/rejected rows exist. This matrix does not authorize weakening the constraints or applying a backfill. It identifies a safer next design task: explicitly separate pre-activation historical records from new maker-checker settlements without inventing history or enabling bypass.

**Status:** documentation/source review only; no SQL execution, no live data access, no database write, and no payment activity.
