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


## Revision 2 — CI confirmation (Run #277)

Commit: `bc5eb6db1344b5033698bab4d3239328b9138cc8`  
GitHub Actions run: `50649101046`

- `static-checks`: **success**. JavaScript syntax, frontend DOM references, private Storage source contract, payout draft source contract, payout UI settlement guard, and multi-seller commission allocation checks passed.
- `migration-release-gate`: **failure**, specifically at `Enforce active payout maker-checker contract`.
- Migration inventory passed before the maker-checker gate. The SQL delimiter check was skipped because the preceding gate failed.
- This is the expected fail-closed outcome: active migrations 001–009 do not yet contain the separate approval/rejection/payment actor fields and enforcement logic. The draft migration remains outside the active migration directory.

## What this run does and does not prove

The passing static job proves the checked source contracts and syntax checks passed. It does not parse or execute the SQL in PostgreSQL, validate RLS against real JWT identities, or prove payout concurrency behavior. The failing migration gate means the repository is not eligible for payout activation.

## Next safe sequence

1. Keep `PAYOUT_SETTLEMENT_ENABLED = false` in the frontend.
2. Select the canonical database generation and perform the SELECT-only legacy payout preflight against that database only after it is explicitly selected.
3. Resolve any legacy approved/paid/rejected rows using evidence; do not invent actor identities or timestamps.
4. Parse and apply the draft only in a disposable isolated PostgreSQL environment, then run the SQL release assertions and two-finance-user maker-checker, concurrency, and audit-event tests.
5. Only after independent review may a separately versioned active migration be prepared. No production migration or settlement activation is authorized by this CI result.
