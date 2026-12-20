# TakiyaHub payout reconciliation and journal test plan

Date: 2026-12-20
Environment reviewed: TakiyaHub-Staging (`gfayftyjrbpxnajxtcve`)
Scope: Read-only schema/function inspection; no migration applied and no live transfer attempted.

## Additional verified findings

### Seller payout request

- `request_seller_payout` requires an authenticated user and approved seller verification.
- It validates positive amount, method/destination lengths and idempotency key length (12–128 characters).
- It uses an advisory transaction lock for the idempotency key and locks the seller profile row to serialize distinct requests by the same seller.
- Reusing a key for the same seller and identical amount/method/masked destination returns the original payout ID; using it for a different request is rejected.
- Available balance is calculated from approved commissions, less positive refund adjustments and existing payout amounts in requested/under_review/approved/processing/paid states.
- Refund adjustments are constrained to positive amounts and unique per commission/refund pair.
- Seller destination is represented by a method and masked text only in the payout row. The inspected schema does not demonstrate a verified payout-account ownership record.

### Journal integrity

- `post_journal_entry` is executable only by service_role among anon/authenticated/service_role in the inspected ACL.
- The function requires at least two journal lines and equal positive debit/credit totals.
- Database constraints enforce each line to be either a positive debit or a positive credit, not both; foreign keys require valid ledger accounts and journal entries.
- Deferred balance guard triggers exist on journal_entries and journal_lines.
- The journal idempotency key is unique. However, when an existing key is supplied, the function returns the existing journal ID without comparing the new source/payload with the original. The service caller must therefore ensure stable key-to-payload mapping and detect mismatched retries.

## Reconciliation design decision required

Do not implement journal posting directly from a browser RPC. The trusted server/service-role path should own the atomic paid-settlement operation, or call a narrowly scoped database function. The operation must:
1. Lock the payout row and verify current status is approved/processing.
2. Confirm a distinct finance reviewer approved it.
3. Validate a payment proof/transaction reference and verified seller destination.
4. Post exactly one balanced journal entry using a stable key such as `payout:<payout_uuid>:paid`.
5. Mark payout paid only in the same database transaction as journal posting.
6. Prevent a retry with the same key but different payout/account/amount from silently succeeding.
7. Reconcile commission settlement without double-counting already paid payout amounts. Decide whether commission status is changed to paid or payout rows are the sole settlement record; do not mix both models inconsistently.
8. Write an immutable audit event with actor, payout, amount, payment reference, journal ID and timestamp.

## Test matrix before any release

| Test | Expected result |
|---|---|
| Unverified seller requests payout | Rejected |
| Amount zero/negative or malformed fields | Rejected |
| Same idempotency key, same request | Original payout ID returned |
| Same idempotency key, changed amount or destination | Rejected |
| Two concurrent payout requests exceed available balance together | At most the affordable request(s) succeed; no over-reservation |
| Refund adjustment reduces payable amount | Request above adjusted balance rejected |
| Seller tries to read another seller's payout/commission | Denied by RLS |
| Non-finance user calls admin review | Rejected |
| Same finance reviewer approves then marks paid | Rejected after two-person control is implemented |
| Paid without valid proof | Rejected |
| Duplicate paid callback/retry | One payout settlement and one journal entry only |
| Journal lines unbalanced, negative or both debit/credit | Rejected by function/constraints |
| Reuse journal key with altered payload | Explicit mismatch rejected by service orchestration |
| Journal account inactive | Transaction rolled back |
| Paid payout vs commission vs ledger totals | Exact reconciliation, no duplicates |

## Release status

**Blocked for live payouts.** The database has useful request-level locking, idempotency, positive line constraints and deferred journal balance guards. It still lacks demonstrated verified seller payout destinations, distinct-reviewer enforcement in the active RPC, an atomic payout-to-ledger settlement path, and runtime tests using separate seller and finance identities.

Do not apply changes to the primary TakiyaHub project. The primary project does not yet have the marketplace payout schema. Keep this work confined to staging until a reviewed migration and isolated tests are ready.
