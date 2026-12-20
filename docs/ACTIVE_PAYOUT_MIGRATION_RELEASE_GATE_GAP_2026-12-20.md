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

## Revision 3 — full-schema PostgreSQL CI evidence (Run #420)

Commit: `e3545d4a4ce4044a01c6df447d84d6960cbc6e6e`  
GitHub Actions run: `50657837770`

Observed job results:

- `full-schema-postgres-release-gate`: **success**. Disposable PostgreSQL initialized, canonical migrations 001–009 applied in order, read-only legacy payout preflight executed, maker-checker draft applied to the disposable schema, full database Release Gate assertions passed, payout lifecycle/RLS checks passed, and concurrent settlement race passed.
- `payout-draft-postgres-test`: **success**. Isolated maker-checker lifecycle/RLS tests and concurrent settlement race passed.
- `static-checks`: **success**.
- `migration-release-gate`: **failure by design / fail-closed** at the active maker-checker source contract.

The active-source check reports that migrations 001–009 still lack `approved_by`, `approved_at`, `rejected_by`, `rejected_at`, `rejection_reason`, and `paid_by`; it also cannot find active RPC guards for approval attribution, distinct approver/payer, and settlement attribution. The maker-checker SQL remains draft-only and is not counted as an active migration.

## Interpretation and next action

This run is stronger than a syntax-only or isolated fixture check: the full canonical migration chain plus the draft passed the disposable PostgreSQL integration gate. It does **not** authorize applying the draft to a live database, and it does not resolve the legacy-row evidence/owner-disposition requirement.

Next work is to reconcile the legacy payout design and review the draft against the successful full-schema test evidence. Keep the active migration gate blocked until a separately versioned migration has passed independent review and the selected canonical database's read-only legacy preflight has been dispositioned with evidence. Do not bypass or weaken the active-source check merely to obtain a green workflow.
