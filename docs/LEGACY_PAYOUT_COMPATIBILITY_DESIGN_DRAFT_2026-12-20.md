# Legacy payout compatibility design — draft for independent review

Date: 2026-12-20

## Status and scope

**DESIGN ONLY — NOT AN ACTIVE MIGRATION.** This document proposes a way to preserve historical payout records while requiring two different finance administrators for every payout settled after maker-checker activation.

No database was queried or changed while preparing this design. No historical payout IDs, actors, timestamps, or payment references are supplied here. No SQL implementation is approved by this document.

## Why the current draft cannot simply be activated

Migration 009 predates separate approval and settlement actor fields. Its paid transition overwrites `reviewed_by` with the actor who marks the request paid. Consequently, a historical paid row cannot prove the original approver from that column alone. The current maker-checker draft validates new actor fields across every existing row, so genuine legacy approved/paid/rejected rows can block constraint validation.

Do not weaken the lifecycle constraint globally, infer missing actors, fabricate timestamps, reverse completed payouts, or reissue money to make old rows fit the new schema.

## Recommended separation: explicit, immutable legacy exception registry

The safest candidate for independent review is a one-time registry of exact pre-activation payout request IDs, separate from the normal maker-checker actor fields.

The registry would need all of the following properties:

1. **Exact allowlist only.** Rows are inserted only by a reviewed one-time migration using an owner-approved list of payout request IDs produced by a protected read-only preflight and evidence review. No wildcard, status-wide, seller-wide, or date-only bypass.
2. **Historical classification.** Each allowlisted row records its original status and a constrained disposition such as `paid_at_activation`, `approved_at_activation`, or `rejected_at_activation`. It must not claim unknown actors are known.
3. **Evidence and accountability.** Each exception has a concise reason, an evidence reference or protected evidence digest, the approving owner/reviewer identity, and a timestamp. Avoid placing private receipts or personal details in public repository docs.
4. **Immutable after activation.** Browser roles receive no direct INSERT/UPDATE/DELETE/TRUNCATE privileges. A narrowly scoped migration/owner path creates the allowlist once. Runtime RPCs cannot add IDs to it. Audit records are append-only.
5. **Pre-activation boundary.** The exception is tied to the exact pre-activation row set, not merely a caller-supplied timestamp. A new payout request must never become eligible for legacy treatment.
6. **No new settlement bypass.** A legacy paid record may remain historically paid with attribution marked unavailable, but an old approved request must receive a fresh, truthful approval under the new process before it can be paid. Every payout newly marked paid after activation must have a non-null approver and payer, with different actor IDs.
7. **No double payment.** Existing paid rows must not be cancelled, recreated, re-posted, or settled again. The existing ledger and transfer evidence remain authoritative and unchanged.
8. **Fail closed.** Missing, conflicting, or unsupported evidence blocks activation until the owner explicitly dispositions the row. No automatic fallback to the legacy exception path.

The registry is only a design candidate. Its exact schema, constraint predicates, trigger protections, grants, RLS, ownership, and migration ordering require independent PostgreSQL review and disposable-database tests.

## Suggested disposition by legacy status

| Existing status | Safe candidate treatment | Prohibited shortcut |
|---|---|---|
| requested / cancelled | Preserve as-is after checking for unexpected review or settlement metadata | Inventing approval or payer fields |
| approved | Reconcile evidence; if still open, perform a fresh maker-checker approval after activation before settlement | Assuming old reviewer data is sufficient without provenance |
| rejected | Preserve history; map actor/time/reason only when supported by trusted evidence, otherwise record an explicit historical exception | Inventing a rejection reason or actor |
| paid | Preserve as completed historical settlement; use a narrow exception if original approver cannot be proven; retain known payer only if independently supported | Copying the old `reviewed_by` into both approver and payer fields, reversing/reissuing the payout |

## Required test plan before an active migration is considered

Build a disposable PostgreSQL database from the exact reviewed migrations 001–009 and use synthetic fixtures only.

- Verify the registry rejects duplicate IDs, post-activation IDs, status mismatches, and attempts by authenticated/anon roles to write.
- Verify legacy paid fixtures remain unchanged and cannot trigger another ledger posting.
- Verify legacy approved fixtures cannot be marked paid until a new approval is recorded by Finance A and settlement is confirmed by a different Finance B.
- Verify new requests cannot be inserted into the registry through any browser RPC or table grant.
- Verify same-actor settlement fails, distinct-actor settlement succeeds once, duplicate/replayed settlement fails, and concurrent settlement produces one payout journal.
- Verify rejection reason, actor/time constraints, audit event capture, event immutability, seller/admin visibility, and cross-seller isolation.
- Verify transaction rollback leaves neither a partial ledger journal nor a false paid status.
- Run the full database Release Gate against the disposable database and retain exact outputs.

No test in this list has been run. Static CI checks are not substitutes for these database tests.

## Owner decisions still required

- Which exact historical rows, if any, have sufficient evidence for a legacy exception?
- What trusted evidence source can establish the original approval and settlement actors?
- Who is authorized to approve the one-time legacy disposition list?
- What should happen to an approved legacy request whose approval provenance cannot be established: expire/cancel it, or require a new approval before settlement?

Until these are answered and the implementation is independently reviewed, keep the maker-checker SQL outside `supabase/migrations`, keep the Release Gate blocked, and keep all real-money payout activity inactive.
