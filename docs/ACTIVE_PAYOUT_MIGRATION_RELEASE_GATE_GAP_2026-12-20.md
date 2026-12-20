# Active payout migration vs Release Gate mismatch — 2026-12-20

## Finding

The repository's database Release Gate already requires the payout maker-checker schema:

- `approved_by` / `approved_at`
- `rejected_by` / `rejected_at` / `rejection_reason`
- `paid_by` / `paid_at`
- Validated actor/time/status consistency constraints, including preserving the original approver when a different finance user records settlement.

However, the active migration inventory remains migrations 001–009. The active payout migration `20261220000900_seller_payout_requests.sql` still has the earlier single-actor settlement behavior: `mark_paid` updates `reviewed_by` to the current actor and does not record a separate `paid_by`. The corrected maker-checker migration 010 is deliberately under `supabase/ops/drafts/`, not the active migrations directory.

This means the database Release Gate and the active migration source are inconsistent. A successful JavaScript/source inventory check does not prove the database schema can pass the SQL Release Gate.

## Change made

Added `scripts/check-payout-maker-checker-active.js` and wired it into the `migration-release-gate` CI job. It checks the active migration source—not the draft folder—for the required actor/timestamp columns and separate settlement attribution. Until the active migration sequence is reconciled, this check intentionally fails closed.

The existing draft remains draft-only. It must not be promoted or applied until the read-only legacy payout preflight has been run against the selected canonical database, historical records have evidence-backed dispositions, and the SQL has been independently reviewed and executed in an isolated PostgreSQL validation environment.

## Expected CI result

- Frontend/static source checks may still pass.
- Migration release gate should report **BLOCKED** while maker-checker exists only in a draft.
- This is an intentional release blocker, not evidence that a production system was changed or damaged.

## No live actions

No migrations were applied. No database was changed. No payout, payment, refund, or transfer was activated. No historical actor, approval timestamp, or settlement evidence was fabricated.
