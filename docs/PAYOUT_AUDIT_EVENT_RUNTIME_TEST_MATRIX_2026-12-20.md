# Payout audit event runtime test matrix — 2026-12-20

## Status and scope

This is a test plan for the draft main-schema payout event log. It is not a test result. The draft SQL is not applied, and these cases have not been run against PostgreSQL. Do not run against primary, staging, or production. Use only a disposable database built from the exact reviewed migrations 001–009 after the legacy-row disposition is approved.

## Required test identities

Use two seller accounts (Seller A and Seller B) and two separate finance-admin accounts (Finance A and Finance B). Do not create or use accounts without explicit owner authorization. Use synthetic payout records and non-transferable test references only in an isolated database.

## Test matrix

| ID | Scenario | Expected result |
|---|---|---|
| EVT-01 | Insert a new requested payout through the approved RPC | Exactly one event with old_status NULL and new_status requested; actor is the authenticated seller |
| EVT-02 | Seller A reads own payout event history | Only Seller A's event rows are visible |
| EVT-03 | Seller A attempts to read Seller B's event history | No Seller B rows are visible |
| EVT-04 | Authorized admin reads event history | Events are visible under the approved admin policy |
| EVT-05 | Anon reads event table | Denied |
| EVT-06 | Authenticated seller directly inserts an event | Denied by table privileges |
| EVT-07 | Authenticated seller directly updates or deletes an event | Denied by table privileges and immutable trigger |
| EVT-08 | Authenticated seller attempts TRUNCATE | Denied by table privileges |
| EVT-09 | Privileged test owner attempts UPDATE, DELETE, and TRUNCATE | Immutable triggers reject all three; separately document privileged owner/superuser bypass limits |
| EVT-10 | Finance A approves a requested payout | Exactly one requested→approved event; approved_by and approved_at recorded |
| EVT-11 | Finance A attempts to mark the same payout paid | Rejected; no paid transition or ledger journal |
| EVT-12 | Finance B marks the approved payout paid with independently verified test reference | Exactly one approved→paid event; original approver retained; paid_by differs; one balanced journal |
| EVT-13 | Finance B retries the paid transition | Rejected or safely idempotent per final RPC contract; no second event or journal |
| EVT-14 | Finance A rejects a requested payout without a reason | Rejected; no status change or event |
| EVT-15 | Finance A rejects with a valid reason | Exactly one requested→rejected event with actor and reason |
| EVT-16 | Seller cancels own requested payout | Exactly one requested→cancelled event |
| EVT-17 | Seller attempts to cancel approved/rejected/paid payout | Rejected; no event |
| EVT-18 | Metadata-only update without a status change | No duplicate lifecycle event |
| EVT-19 | A payout transition fails after event-trigger invocation due to a later constraint/ledger error | Entire transaction rolls back; neither payout transition nor event remains |
| EVT-20 | Two Finance B-like admins race to settle one approved request | Row lock and state guard permit at most one paid transition, one journal and one paid event |

## Evidence to capture

For every test, record:
- test case ID and isolated database migration version;
- role/user identity labels (never passwords or tokens);
- RPC result and SQLSTATE for expected denials;
- before/after payout status;
- event count and old/new status;
- ledger transaction count and debit/credit totals for settlement cases;
- confirmation that no external payment call occurred.

Do not include production customer data, secrets, access tokens, or actual payment references in test evidence.

## Release blockers

- The current draft's blanket constraint validation may fail on legacy rows; resolve using the separately reviewed legacy attribution matrix and owner-approved disposition. Do not fabricate historical actors.
- The event table and triggers require real PostgreSQL execution; static string checks cannot prove RLS policy behavior, trigger execution, ACL inheritance, transaction rollback, or race safety.
- The current active migration 009 still lacks distinct approver/payer fields and event log controls. The draft remains outside the active migrations folder.
- No live database, real payout, provider integration, or production activation is authorized by this test plan.

**Conclusion:** event-log security and lifecycle correctness remain unverified until every applicable test passes on a disposable database and receives independent SQL review.
