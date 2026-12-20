# Payout maker-checker draft review — 2026-12-20

## Scope and result

Read-only comparison of:
- `supabase/ops/drafts/main_schema_payout_maker_checker_010_draft.sql`
- active main migrations `20261220000100_core_marketplace.sql`, `20261220000200_security_hardening.sql`, and `20261220000900_seller_payout_requests.sql`
- `supabase/ops/drafts/payout_maker_checker_design.md`

No SQL was executed. No database was changed. This is a source-level review, not an independent PostgreSQL execution or security certification.

## Confirmed schema matches

The draft's references to the following payout fields match migration 009:
- `seller_payout_requests.id`, `seller_id`, `status`, `amount_minor`
- `admin_note`, `transfer_reference`, `reviewed_by`, `reviewed_at`, `paid_at`, `updated_at`

Migration 009 confirms `transfer_reference` is unique. The core migration confirms the ledger entry columns `transaction_id`, `account_id`, `debit_minor`, and `credit_minor`; the balanced-journal helper signature is `ledger_transaction_is_balanced(uuid)`. The payout draft uses that signature.

The draft also preserves the existing four-argument RPC signature:
`admin_review_seller_payout(uuid,text,text,text)`.

## Blocking findings before this draft can become an active migration

### 1. Legacy approved/paid rows have no new actor attribution

The new `approved_by` and `paid_by` fields are nullable. Existing rows created under migration 009 will not automatically acquire truthful values. The draft correctly refuses to settle an approved legacy row when `approved_by` is null, but it does not provide a controlled backfill or legacy-row disposition plan.

Required: inspect row counts and statuses in an isolated copy; decide whether legacy requests are cancelled/re-requested, independently re-reviewed, or handled through a separately approved evidence-backed backfill. Never fabricate historical actor identities.

### 2. Approval/rejection timestamps and rejection reason are incomplete

The design document calls for explicit `approved_at`, `rejected_at`, and a non-empty rejection reason. The SQL draft reuses `reviewed_at`, adds actor IDs, and permits a rejection with an empty note. This is not yet equivalent to the approved design.

Required: settle the final column contract and enforce a non-empty rejection reason plus actor/time consistency in database constraints and RPC logic.

### 3. Event log does not record initial request creation

The trigger records status changes on UPDATE only. It does not create the initial `requested` event when the seller creates a payout request. The audit trail therefore begins only at the first status transition.

Required: add a narrowly scoped INSERT capture path or explicitly define and document that the request row itself is the creation record. Test that each transition produces exactly one immutable event.

### 4. Event audit policy and trigger ownership need PostgreSQL runtime validation

The draft grants authenticated SELECT only and relies on a SECURITY DEFINER trigger function to append events. Review the function owner, table owner, RLS bypass behavior, and trigger execution privileges in a disposable PostgreSQL/Supabase environment. Static source checks cannot prove this path works safely.

### 5. Concurrency and duplicate posting remain untested

The row lock and status guard are promising, and the unique transfer-reference constraint already exists. But only a database race test can prove two concurrent settlement calls produce one payout journal and one paid transition, including rollback behavior if journal validation fails.

### 6. Approval and paid status constraints are not fully encoded

The actor inequality check prevents a row from having the same non-null approver and payer. The RPC also checks the current actor against `approved_by`. Before release, add constraints for valid actor/timestamp/status combinations, while accounting for the legacy-row remediation decision.

## Safe next validation batch

1. Fetch and review the complete ordered migration sequence, including migration 008's seller ledger-account changes.
2. Revise the draft to resolve findings 1–3 and add status/actor/timestamp consistency assertions.
3. Run a real PostgreSQL parser/apply test only in a disposable isolated database built from migrations 001–009. Do not use Primary or Staging.
4. Run authenticated tests with two separately controlled finance-admin identities, including same-actor rejection, distinct-actor success, rejection reason, duplicate reference, concurrent settlement, event immutability, and seller read isolation.
5. Only after all results are reviewed, consider asking the owner to approve a canonical schema and any live migration. No live migration or payout activation is authorized by this review.

## Current status

Payout maker-checker draft remains **NOT READY TO APPLY**. Existing CI checks are static source-contract checks only. No live database writes, migrations, real transfers, or provider integrations were performed.
