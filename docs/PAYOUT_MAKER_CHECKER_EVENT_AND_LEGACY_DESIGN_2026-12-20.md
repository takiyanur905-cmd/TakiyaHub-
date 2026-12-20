# Payout maker-checker follow-up design — event completeness and legacy safety

**Status: design only. No SQL executed. Not an active migration.**

## New source facts confirmed

The ordered main migration sequence confirms:
- Migration 001 creates ledger accounts, transactions, entries, the balanced-journal helper, and seed clearing account `1000`.
- Migration 003 adds `ledger_accounts.seller_id`, creates the unique seller-account index, and adds a unique ledger reference index on `(reference_type, reference_id)` for non-null references.
- Migration 008 reads seller-specific ledger balances.
- Migration 009 creates payout requests and the current single-reviewer workflow.

This resolves the earlier source-review question about `seller_id`: it is introduced by migration 003, before payout migration 009. The draft's seller ledger-account lookup therefore matches the ordered source schema.

## Required draft changes before SQL execution

### A. Explicit lifecycle timestamps and rejection reason

The draft design requires:
- `approved_by` and `approved_at`
- `rejected_by`, `rejected_at`, and a non-empty rejection reason
- `paid_by` and existing `paid_at`

Do not overload `reviewed_at` as the only lifecycle timestamp. Keep `reviewed_by/reviewed_at` temporarily for compatibility if needed, but the new fields must be authoritative.

Database consistency rules should ultimately enforce:
- status `approved`: approval actor and timestamp exist; rejection and paid fields absent.
- status `rejected`: rejection actor, timestamp and reason exist; approval and paid fields absent.
- status `paid`: approval actor/time and paid actor/time exist; actors differ; unique transfer reference exists.
- status `requested` or `cancelled`: no approval/rejection/paid actor or timestamp.
- Any legacy rows must be remediated before validating these constraints. Do not fabricate actors or timestamps.

### B. Require a rejection reason

The reject branch must reject null, blank, or whitespace-only notes. Persist a separate `rejection_reason` field (or explicitly approved canonical reason field), rather than making a generic admin note carry multiple meanings. Keep a bounded length.

### C. Record initial request creation

Current event trigger is UPDATE-only and records status changes. Add an INSERT capture path for the initial `requested` row, with:
- `old_status = null`
- `new_status = 'requested'`
- `actor_id = auth.uid()`
- no approval, rejection, or paid actor

The capture implementation must branch on `TG_OP`; it must never dereference `OLD` on INSERT. Ensure exactly one event per successful request and one per status transition. If seller request RPC uses SECURITY DEFINER, verify whether `auth.uid()` remains the correct actor and test it with real JWT claims.

### D. Audit event payload and immutability

Add an explicit action/event type (request_created, approved, rejected, marked_paid, cancelled), reason/note, transfer reference when applicable, and timestamp. Preserve the seller ID snapshot for owner filtering. Reject direct INSERT/UPDATE/DELETE/TRUNCATE from browser roles. Trigger-owned inserts must be verified under the actual table/function owner and RLS configuration.

### E. Atomic settlement and duplicate protection

Migration 003 already creates a unique ledger reference index on `(reference_type, reference_id)`. Settlement should use the payout request ID as the ledger reference and rely on this uniqueness as a second line of defence, in addition to:
- `SELECT ... FOR UPDATE` on the payout request
- status must be approved
- caller differs from `approved_by`
- unique transfer reference
- balanced ledger journal
- one paid transition and one event

Test transaction rollback if any journal or event step fails. Test two concurrent settlement attempts using separate database sessions.

## Isolated validation matrix

| Case | Expected result |
|---|---|
| New payout request | One requested row and exactly one creation event |
| Approve with Finance A | Approved actor/time recorded; one approval event |
| Reject without reason | Rejected with error; no state change/event |
| Reject with valid reason | Rejection actor/time/reason recorded |
| Finance A marks own approval paid | Rejected; no journal/event |
| Finance B marks approved payout paid | One paid transition, one journal, one event |
| Repeat settlement | No second journal or paid event |
| Two concurrent settlement attempts | Exactly one succeeds |
| Duplicate transfer reference | Rejected; no partial journal |
| Seller reads another seller's event | No rows returned |
| Seller/client mutates event table | Denied |
| Event UPDATE/DELETE/TRUNCATE | Denied, including privileged accidental paths where trigger applies |
| Legacy approved row with null approver | Blocked from settlement pending explicit remediation |
| Legacy paid row | Historical attribution preserved as unknown; never backfilled with guessed actor |

## Next gate

1. Revise the SQL draft to implement A–E.
2. Re-run source checks and inspect the complete diff.
3. Build a disposable database from migrations 001–009; never use Primary or Staging for this.
4. Run SQL parse/apply, constraints, RLS, trigger-owner and two-admin concurrency tests.
5. Only then present the resulting migration for owner review. No current work authorizes applying it to any live database.

## Safety boundary

No provider is configured. No actual payment, payout, bank/MFS transfer, or production data write is part of this design.

## Revision 3 — reviewer attribution and legacy preflight

The current draft preserves the original approval reviewer in the compatibility fields `reviewed_by/reviewed_at` when a second administrator records settlement. The distinct settlement actor/time remain in `paid_by/paid_at`. Rejection similarly requires the compatibility reviewer/time to match `rejected_by/rejected_at`. The lifecycle constraint and Release Gate assert these relationships.

The SELECT-only legacy preflight now lists **all** legacy approved, rejected, and paid requests for evidence-backed disposition, not merely rows with missing old metadata. This is necessary because migration 009 did not store separate approver and payer identities. A complete-looking old `reviewed_by` value cannot establish both roles.

No historical actor or timestamp may be guessed. No SQL has been run and no database has been changed.
