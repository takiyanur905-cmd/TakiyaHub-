# Draft design — two-person seller payout control

**Status: design only. Not an executable migration. Do not apply to Primary or Staging.**

## Goal

A payout request must not be approved and marked paid by the same person. Marking paid is an accounting record after an independently verified external transfer; it does not initiate a transfer.

## Proposed payout lifecycle

`requested → approved → paid`
and
`requested → rejected`
and
`requested → cancelled` (seller only, before approval).

No direct status edits from browser clients. All transitions occur through narrowly scoped RPCs.

## Proposed data model additions

Add explicit fields to `seller_payout_requests`:

- `approved_by uuid references profiles(id)`
- `approved_at timestamptz`
- `rejected_by uuid references profiles(id)`
- `rejected_at timestamptz`
- `paid_by uuid references profiles(id)`
- `paid_at timestamptz` (already exists)
- Preserve `reviewed_by` only for backward compatibility during a controlled migration; do not use it as the canonical actor field.
- Keep `transfer_reference` unique and require it for the paid transition.

Add append-only `seller_payout_events` with:
- event ID, payout request ID, old status, new status, actor ID, action, reason/note, transfer reference (when paid), timestamp.
- Foreign keys to payout request and profile.
- No direct INSERT/UPDATE/DELETE for anon or authenticated clients.
- Insert events only from the transition RPC/trigger path.
- UPDATE and DELETE rejected by an immutability trigger.

## Transition rules

### Approve
- Caller must be active admin/finance role according to the selected canonical role model.
- Payout must be `requested`.
- Set `approved_by=auth.uid()`, `approved_at=now()`, status `approved`.
- Record one audit event.
- Do not send money.

### Reject
- Caller must be authorized reviewer.
- Payout must be `requested`.
- Set `rejected_by=auth.uid()`, `rejected_at=now()`, status `rejected`.
- Require a non-empty reason.
- Record one audit event.

### Mark paid
- Caller must be an active authorized settlement role.
- Payout must be `approved`.
- `auth.uid()` must differ from `approved_by`.
- Require a verified external transfer reference and proof/receipt reference under the approved evidence policy.
- Recheck seller payable and payout reservation under row locks.
- Post exactly one balanced immutable ledger journal.
- Set `paid_by=auth.uid()`, `paid_at=now()`, status `paid`.
- Record one audit event.
- A repeated request must fail safely or return the same already-recorded result without duplicate ledger posting.

### Cancel
- Seller may cancel only their own `requested` payout.
- Cannot cancel after approval.

## Role separation

The final design must name the allowed role(s) for approval and settlement. If both roles are represented by the same finance-admin role, the database must still enforce different user IDs. Consider a distinct settlement role only if the business has enough trusted staff; do not invent roles solely to pass a test.

## Required constraints and tests

- Approved payout must have both `approved_by` and `approved_at`.
- Paid payout must have `approved_by`, `paid_by`, `paid_at`, transfer reference, and `paid_by <> approved_by`.
- Rejected payout must have rejection actor/time/reason.
- Requested/cancelled rows must not claim approval or settlement.
- Seller cannot read or change another seller's payout.
- Non-admin cannot approve/reject/settle.
- Approver attempting to mark the same payout paid is rejected.
- A different authorized settlement user can mark it paid once.
- Concurrent settlement attempts create only one journal.
- Duplicate transfer reference is rejected.
- Journal debit equals credit and seller payable is reduced exactly once.
- Event history cannot be edited or deleted by browser roles.
- No actual payment provider call is made by this database workflow.

## Frontend changes required later

- Show separate approval and settlement actor/timestamps in admin payout detail.
- Hide/disable Mark Paid for the same account that approved the payout.
- Settlement view must capture external reference and proof evidence.
- Show event history and distinguish "Approved" from "Paid".
- Do not label a payout as completed merely because it was approved.

## Dependencies and non-goals

- This design is for the main-branch `seller_payout_requests` model (BDT minor units), not Staging's `payouts`/paisa schema.
- Refund maker-checker is separate; current main migrations 001–009 do not implement a refund workflow.
- No bank, bKash, Rocket, Nagad or other provider integration is specified.
- No automatic payout, real-money transfer, or manual transfer action is performed by this design.

**Next gate:** convert this design into a reviewed migration and update the release assertions only after the canonical schema is approved. Then validate on an isolated copy of migrations 001–009 with controlled test identities. Never apply this draft directly to a live project.
