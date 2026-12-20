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

## Revision 2 — source changes now present

The current draft has since been revised to:
- capture the initial request INSERT and later status changes, branching on `TG_OP` so `OLD` is not read on INSERT;
- require a rejection reason of at least five characters and persist rejection actor/time/reason separately;
- add approval actor/time, rejection actor/time/reason, and lifecycle-status consistency constraints;
- validate those constraints before commit. This is intentionally fail-closed: legacy approved, paid, or rejected rows lacking truthful historical evidence will abort the migration. No actor identities or timestamps may be invented;
- retain the different-approver-and-payer check and immutable event log.

The source checker and database Release Gate assertions have been strengthened to check these controls.


## Read-only legacy preflight added

A SELECT-only query file now exists at `supabase/ops/payout_legacy_read_only_preflight.sql`. It reports aggregate status/evidence counts and identifies legacy rows that would block the new lifecycle constraints. It must be run only on a disposable clone after migrations 001–009. It has not been run against Primary, Staging, or Production. Any returned row requires an evidence-backed disposition; historical actors/timestamps must never be guessed.

## Remaining blockers

1. The SQL has not been parsed or applied by PostgreSQL. Dollar-quote balance and source-contract checks are not a SQL parser.
2. Constraint validation will intentionally fail if any legacy rows violate the new lifecycle contract. A read-only count/status/evidence review in a disposable clone is required before considering the draft.
3. Event trigger ownership, SECURITY DEFINER execution, RLS, seller event visibility, and trigger immutability need isolated runtime tests.
4. Two-session concurrent settlement, duplicate reference, journal rollback, and exactly-once event/journal behavior remain untested.
5. No live database has been changed; no real transfer or payout is activated.

## Current status

Payout maker-checker remains **NOT READY TO APPLY**. The new source checks are not a runtime security certification. The draft remains outside the active migrations directory and must not be run on Primary or Staging.

## Revision 3 — reviewer attribution preserved

A source-level consistency issue was found and corrected before any database execution:
- Migration 009 writes the settlement actor into the legacy `reviewed_by` field while retaining the earlier `reviewed_at` timestamp. That makes the pair ambiguous for a paid request.
- The draft now leaves `reviewed_by/reviewed_at` tied to the original approval reviewer/time when Finance B marks the payout paid. The dedicated `paid_by/paid_at` fields record Finance B separately.
- The lifecycle constraint now requires approved rows to match `reviewed_by=approved_by` and `reviewed_at=approved_at`; rejected rows to match `reviewed_by=rejected_by` and `reviewed_at=rejected_at`; and paid rows to preserve the original approval attribution.
- The source checker and database Release Gate assertions now check these relationships.

The legacy preflight was also corrected: **every existing approved, rejected, or paid request is now listed for evidence-backed disposition**, even if old reviewer/timestamp/reference fields appear complete. Migration 009 cannot prove the new separate approver and payer identities from those legacy fields. Requested/cancelled rows are still checked for unexpected review or settlement data.

This remains a source-only change. The SQL has not been parsed or applied by PostgreSQL, and the legacy preflight has not been executed. The draft remains NOT READY TO APPLY.


## Revision 4 — settlement attribution asserted at the database gate

The SQL Release Gate now inspects the validated lifecycle constraint for all three paid-state requirements:
- a non-null `paid_by`;
- a non-null `paid_at`;
- `approved_by <> paid_by`.

The draft source checker also requires these paid-state conditions and verifies that the database Release Gate checks them. This closes a gap where a test could previously confirm the distinct-actor RPC branch but fail to assert that the stored paid row itself contains a separate payer and settlement timestamp.

The Release Gate script is a database assertion suite, not a migration and not a test that has been executed. The updated SQL has not been run against PostgreSQL. The maker-checker draft remains outside active migrations and NOT READY TO APPLY.


## Revision 5 — legacy attribution evidence matrix

Added `docs/PAYOUT_LEGACY_ATTRIBUTION_EVIDENCE_MATRIX_2026-12-20.md` after comparing each status branch in active migration 009 with the proposed actor fields.

Key source-derived distinction:
- For an `approved` row, `reviewed_by/reviewed_at` are written by the approval branch and may be candidates for approval attribution after row-level provenance is checked.
- For a `rejected` row, those fields and `admin_note` may be candidates for rejection attribution only when actor/time/reason are present and independently supported.
- For a `paid` row, migration 009 writes `reviewed_by=auth.uid()` again during settlement. The old row therefore cannot prove the original approver; a populated reviewer field must not be copied into both actor fields.

A completed legacy paid payout must not be cancelled or recreated just to satisfy new columns. Any exception for historical rows must be narrow, immutable, tied to an owner-approved pre-activation row set, and incapable of bypassing maker-checker for new payouts.

This is still documentation/source review only. No legacy rows were queried, no backfill was written, no SQL was executed, and no database was changed.


## Revision 6 — audit-event ACL and visibility assertions

A further source review confirmed the draft intends the payout event table to be readable only through an authenticated SELECT grant constrained by RLS, with no direct browser-role INSERT/UPDATE/DELETE/TRUNCATE privileges. The event capture trigger uses a fixed-search-path SECURITY DEFINER function whose direct execution is revoked from public, anon, and authenticated roles.

The database Release Gate now asserts:
- authenticated has SELECT but no direct write/truncate privileges on seller_payout_events;
- anon has no table privileges;
- the owner/admin SELECT policy is present and scoped through the seller payout request;
- the event capture function is SECURITY DEFINER with a configured search_path and is not directly executable by anon/authenticated.

The static source checker also checks the corresponding draft and Release Gate clauses. These checks are still source assertions until run against an isolated database. They do not prove the actual policy expression, function owner, role inheritance, trigger behavior, or bypass resistance at runtime.

**No SQL was executed and no database was changed.** The payout draft remains NOT READY TO APPLY; PostgreSQL ACL/RLS behavior, two-user isolation, append-only enforcement under privileged roles, and concurrent settlement still require isolated runtime tests.


## Revision 7 — SQL block delimiter correction and CI guard

A source inspection found two anonymous PL/pgSQL DO blocks in the draft opened with a single-dollar delimiter while closing with the double-dollar delimiter. Both openers have been corrected to `DO $$`, and the draft checker now rejects a single-dollar DO opener and checks the count of DO openers against `END $$;` closers.

The resulting GitHub Actions run reports **Static Checks: successful**. The separate Migration Release Gate still fails at the active payout maker-checker contract because migration 009 has not been replaced by an approved active migration. This is an intentional fail-closed block, not a SQL parser result. The SQL delimiter step is skipped when the active maker-checker gate fails.

The correction does not establish PostgreSQL syntax validity or runtime security. The draft remains outside active migrations and NOT READY TO APPLY. No database was changed and no payment or payout was activated.


## Revision 8 — Release Gate assertion block terminator correction

A separate source inspection found that the final anonymous PL/pgSQL block in `supabase/tests/release_gate_assertions.sql` closed with `END $;` although it opened with `DO $$`. Corrected the terminator to `END $$;` and extended the payout maker-checker source checker to require the exact closing boundary before the final success SELECT. This prevents the malformed test script from remaining hidden behind the earlier fail-closed active-migration gate.

The correction is source-level only. The Release Gate SQL has not yet been executed by PostgreSQL, and no disposable database runtime test has been performed. The active migration 009 gate remains blocked; the maker-checker draft remains NOT READY TO APPLY.


## Revision 9 — Expanded payout lifecycle source assertions

Expanded `scripts/check-payout-maker-checker-draft.js` to check additional fail-closed source invariants in the draft: admin identity and action allow-list, requested/approved state transitions, payout row locking, seller payable account locking, external transfer-reference length bounds, ledger transaction and entry creation, balanced-ledger verification before paid status, event actor attribution, seller-owned/admin event visibility, and rejection of audit-event UPDATE/DELETE. These checks improve regression detection but remain text/source-contract assertions; they do not parse or execute PostgreSQL, prove concurrency behavior, or replace isolated database runtime tests. The draft remains separate from active migrations and is NOT READY TO APPLY.


## Revision 10 — open-state legacy review metadata guard

A further source review found that the lifecycle constraint required the new actor fields to be empty for `requested` and `cancelled` rows, but did not explicitly require the legacy `reviewed_by` and `reviewed_at` fields to be empty in those states. The reviewed draft now requires both legacy review fields, the new approval/rejection fields, rejection reason, payer, paid timestamp, and transfer reference to be null for `requested` and `cancelled` states.

The static draft checker now asserts the requested/cancelled clauses, and the SQL Release Gate now inspects the catalog-rendered constraint definition for both conditions. This makes unexpected legacy review metadata fail closed rather than allowing a row to appear open while carrying historical review attribution.

This is a source-level correction only. It may expose additional legacy rows during constraint validation and does not resolve them automatically. The read-only preflight must be reviewed on an isolated clone, and the SQL must be executed and tested in disposable PostgreSQL. No active migration was changed, no database was modified, and the Release Gate remains intentionally blocked until maker-checker is part of the reviewed active migration sequence.

## Revision 11 — CI result after Revision 10

The GitHub Actions runs triggered by the Revision 10 source and Release Gate assertion changes have completed:
- Run #391 (commit `923b744ad1fd70f0bd1c1469067ac118276e57f8`): Static Checks **successful**; Migration Release Gate **failed** at the active payout maker-checker contract.
- Run #392 (commit `3489787018995c3635ab3d184631428f65b2d60d`): Static Checks **successful**; Migration Release Gate **failed** at the same active payout maker-checker contract.

The static job confirms the source-contract scripts pass, including the payout draft checker, preflight checker, legacy attribution checker, commission allocation checker, auth lifecycle checker, refund guard, and digital-transfer guard. The failed Release Gate is expected under the current repository state: active migration 009 still lacks the maker-checker columns and distinct approver/payer enforcement. The draft remains outside the active migrations directory.

These CI results do **not** prove PostgreSQL syntax validity or runtime behavior. The SQL delimiter step is skipped after the active migration gate fails. No SQL was run, no database was changed, and no payment or payout was activated. The next valid evidence step remains an isolated disposable PostgreSQL test environment; no Primary or Staging migration is authorized.

## Revision 12 — Documentation-only CI confirmation

Run #393 (commit `fae00be659e2f71c67ec0ccc6b099984a3db6dcc`) completed after the Revision 11 documentation update. Static Checks **successful**; Migration Release Gate **failed** at the expected active payout maker-checker contract. The documentation-only commit did not change SQL or application behavior. This confirms the source-check workflow remains green, but does not advance database readiness. No PostgreSQL execution or live database test occurred.

## Revision 13 — CI #394 and active-to-draft transition recheck

Re-fetched the exact active migration 009, the complete maker-checker draft, the payout source checker, and the database Release Gate assertions from `main`.

Confirmed again that active migration 009 has the legacy reviewer fields and `paid_at`, but does not have `approved_by`, `approved_at`, `rejected_by`, `rejected_at`, `rejection_reason`, or `paid_by`. Its current `mark_paid` branch also writes the settlement actor into `reviewed_by`; the draft correctly changes that behavior so `reviewed_by/reviewed_at` remain the original approval attribution and `paid_by/paid_at` record the distinct settlement actor.

Checked the draft's state transition assignments against its lifecycle constraint:
- approve writes reviewer and approver identity/time and clears rejection metadata;
- reject writes reviewer and rejector identity/time and a required reason;
- mark-paid preserves approval attribution and writes a distinct payer/time plus a transfer reference;
- requested/cancelled rows are required to have no review or settlement metadata;
- initial INSERT and status changes are captured by the event trigger, with an INSERT-specific branch before any OLD-row access.

No new source defect was confirmed in this pass. This is still a static review only; it does not establish SQL parser acceptance, RLS/ACL behavior, or transaction/concurrency correctness.

GitHub Actions run #394 (commit `dd1c29c8a84236e84bdf46fcb663ce521db8053a`) completed:
- `static-checks`: **successful** (including the payout maker-checker draft contract check);
- `migration-release-gate`: **failed** at `Enforce active payout maker-checker contract`, before the SQL delimiter step.

This failure is the expected fail-closed result while active migration 009 does not yet contain the maker-checker contract. It is not a PostgreSQL syntax failure and not evidence that the draft was applied. No SQL was executed, no database was changed, and no payout/payment was activated.

**Status remains NOT READY TO APPLY.** The next blocker is not another source-text assertion: it is an isolated PostgreSQL test environment and evidence-backed legacy-row disposition. Primary and Staging remain out of bounds for applying this draft.

## Revision 14 — first isolated PostgreSQL execution and lifecycle test

Added a dedicated GitHub Actions job, \`payout-draft-postgres-test\`, using an ephemeral PostgreSQL 16 service container. The job creates a disposable minimal schema fixture, applies the draft SQL, and runs two-admin lifecycle assertions. It does not connect to Primary, Staging, or Production.

Run #398 initially exposed a test-fixture defect: the seed ledger entry omitted its required \`transaction_id\`. The draft SQL itself applied successfully in that run; the lifecycle test stopped while seeding the disposable ledger. The fixture was corrected to create a seed ledger transaction and reference it.

Run #399 (commit \`91c6a42580eabfe4d773e3bceee9071e1977c2f6\`) results:
- Static Checks: **successful**.
- Disposable PostgreSQL 16 fixture: **successful**.
- Apply maker-checker draft SQL: **successful**.
- Two-admin lifecycle and RLS runtime assertions: **successful**.
- Migration Release Gate: **still blocked**, because active migration 009 remains unchanged and does not contain the maker-checker contract.

The passing disposable runtime assertions cover:
- initial payout INSERT event capture;
- Finance A approval attribution;
- rejection of Finance A attempting to mark the same payout paid;
- Finance B settlement with external reference;
- preservation of approver identity and separate payer identity;
- exactly one payout ledger journal and three lifecycle events for the paid request;
- rejection reason minimum length;
- seller RLS visibility of own events and denial of another seller's events;
- rejection of audit-event UPDATE and DELETE by the append-only trigger.

**Scope limitation:** this is real PostgreSQL 16 execution of the draft against a purpose-built minimal fixture, not a full application of migrations 001–009 and not a complete Supabase Auth/Storage/ACL production-equivalence test. It does not test concurrent two-session settlement, legacy data, actual Supabase role ownership, or the complete Release Gate SQL. Those remain required before an active migration or live rollout.

No active migration was changed, no hosted database was modified, and no money was transferred. The maker-checker draft remains **NOT READY TO APPLY** until full-schema isolated validation and evidence-backed legacy-row disposition are complete.

## Revision 15 — concurrent settlement race test passed

Added a separate shell-driven two-session race test to the disposable PostgreSQL 16 CI job. After Finance A approves a fresh payout, two different finance identities start settlement attempts together after a synchronized delay, each using a different transfer reference.

Run #405 (commit \`ba6c097d27bdcf59448acb9341b2fb8392e8235b\`) completed:
- Static Checks: **successful**.
- Draft SQL apply in disposable PostgreSQL 16: **successful**.
- Two-admin lifecycle and seller RLS checks: **successful**.
- Concurrent settlement race: **successful** — exactly one settlement call succeeded; final state was paid; exactly one payout journal and one paid transition event sequence were recorded.
- Active Migration Release Gate: **still blocked**, because maker-checker is not in active migration 009.

The concurrency test exercises the draft's row-lock/status guard against two simultaneous sessions. It is not a full Supabase production-equivalence test and does not resolve existing hosted database legacy payout rows. The draft remains separate from active migrations and NOT READY TO APPLY.


## Revision 16 — expanded PostgreSQL checks and full migration-chain CI

Run #409 (commit \`efa88248a4a6d45ef78507d97511d79bb49cefd3\`) completed:
- Static Checks: **successful**.
- Disposable PostgreSQL 16 fixture build: **successful**.
- Maker-checker draft application: **successful**.
- Lifecycle, rejection-reason, one-open-request, seller/admin audit visibility, event ACL/immutability, and concurrent settlement tests: **successful**.
- Concurrent race again confirmed exactly one settlement winner, one journal, and one paid transition.
- Active Migration Release Gate: **blocked by design**, because active migration 009 does not yet contain maker-checker.

The isolated runtime test now also asserts that a second open request for the same seller violates the unique partial index, that Finance Admin can read the audit trail, and that anon/authenticated cannot directly insert/update/delete payout events. This remains a purpose-built fixture test.

To close the largest remaining gap, added a separate CI job \`full-schema-postgres-release-gate\` and a minimal disposable Supabase Auth/Storage catalog bootstrap. The new job attempts to apply the actual canonical migrations 001–009 in order, apply the maker-checker draft, and execute the existing full \`release_gate_assertions.sql\` against PostgreSQL 16. It uses only an ephemeral CI container and local catalog stubs; it does not connect to any hosted Supabase project.

Run #411 (commit \`5ffea2cbb23e5c6c0e7b81960dedede378d7b40f\`) was started with this additional job. At the time of this revision, the full-schema job was still initializing its PostgreSQL service container; **no result is claimed yet**. The independent static checks passed, and the active-migration Release Gate remained blocked as expected.

**Important scope:** the new full-schema job, if it passes, will prove that the SQL migration chain and draft execute against PostgreSQL 16 with the explicitly documented Auth/Storage stubs and that the SQL Release Gate assertions pass in that disposable environment. It will not prove equivalence to Supabase's managed Auth/Storage internals, actual hosted RLS behavior under real JWTs, real external payment transfers, legacy data compatibility, or production readiness.

No active migration was changed, no hosted database was modified, and no money was transferred. Draft remains separate and NOT READY TO APPLY pending full-schema results, legacy payout evidence review, and owner approval for any hosted schema change.


## Revision 17 — full canonical migration chain and database Release Gate passed

Run #411 (commit \`5ffea2cbb23e5c6c0e7b81960dedede378d7b40f\`) completed:
- Static Checks: **successful**.
- Isolated payout fixture lifecycle/RLS/concurrency job: **successful**.
- Full-schema PostgreSQL 16 job: **successful**.
  - Supabase Auth/Storage catalog bootstrap: successful.
  - Canonical migrations 001–009 applied in exact order: successful.
  - Maker-checker draft 010 applied to the disposable full schema: successful.
  - The complete \`supabase/tests/release_gate_assertions.sql\` script executed: successful, returning **“TakiyaHub database security assertions passed”**.
- The separate active-migration source Release Gate remained **blocked**, as intended, because maker-checker is still a draft and has not been promoted into the active migration sequence.

This is a material validation milestone: the actual 001–009 migration chain and draft 010 are now proven to parse and execute together in PostgreSQL 16 against a full disposable marketplace schema, and the complete database Release Gate assertions pass in that environment. This supersedes the earlier limitation that only the draft had been applied to a purpose-built payout-only fixture.

The test environment still uses minimal local Auth/Storage catalog stubs, not Supabase-managed services. It does not prove managed Supabase behavior, production data compatibility, live JWT isolation, real browser flows, or any external payment transfer. Most importantly, the disposable database starts with no legacy payout rows. The draft's fail-closed validation of historical payout actor attribution therefore remains untested against the actual hosted legacy data.

A further step has now been added to run payout lifecycle/RLS and the concurrent settlement race against the **full migration schema**, not just the payout-only fixture. The run for that expanded step is pending at the time of this revision.

No active migration was promoted, no hosted database was modified, and no money was transferred. The maker-checker draft remains separate from active migrations until legacy payout evidence is resolved and a controlled owner-approved rollout is planned.


## Revision 18 — full-schema maker-checker lifecycle and concurrency passed

Run #415 (commit \`ffa45278442c524db25bab2bd09470e0ba4c6abc\`) completed its substantive checks:
- Static Checks: **successful**.
- Full canonical migrations 001–009 on disposable PostgreSQL 16: **successful**.
- Maker-checker draft 010 on that full schema: **successful**.
- Full database Release Gate assertions: **successful**.
- Full-schema payout lifecycle/RLS runtime test: **successful**.
- Full-schema concurrent settlement race: **successful**.
- Separate payout-only fixture lifecycle/RLS/concurrency job: **successful**.
- Active migration source gate: **blocked**, because active migration 009 remains unchanged and maker-checker is still draft-only.

The full-schema runtime log explicitly reported:
- \`TakiyaHub database security assertions passed\`;
- \`full-schema payout maker-checker runtime checks passed\`;
- \`Concurrent payout settlement race passed: exactly one payer, one journal, one paid transition.\`

The full-schema runtime test used the actual migration-created tables, policies, RPCs, ledger accounts, immutable ledger triggers, and payout audit event trigger. It seeded test users in the disposable Auth stub, promoted test Finance identities under the trusted database owner, seeded a balanced seller payable journal, and exercised the two-person approval/settlement path. The race test then ran two concurrent Finance settlement sessions against the full schema and confirmed only one paid transition/journal.

This materially improves confidence in SQL execution and the payout state machine, but the test remains an ephemeral PostgreSQL environment with local Auth/Storage stubs. It does not validate Supabase-managed service internals or hosted legacy payout rows. The migration draft intentionally validates historical actor/time consistency and can abort when legacy rows lack trustworthy evidence. No historical actor data may be fabricated to make it pass.

**Next remaining release blocker:** perform a read-only, evidence-backed legacy payout inventory on the chosen canonical hosted database, then prepare a separately reviewed migration plan for any historical rows that cannot satisfy the maker-checker constraints. Do not promote draft 010 or modify a hosted database until that data disposition and owner approval are complete.

No active migration was promoted, no hosted database was modified, and no real payout was sent.


## Revision 10 — active Migration 010 and disposable PostgreSQL verification

The maker-checker SQL is now promoted from the draft-only folder into the ordered active migration set as `supabase/migrations/20261220001000_seller_payout_maker_checker.sql`. The active migration adds separate approval and payer attribution, rejection actor/time/reason, status/actor consistency constraints, and an append-only payout lifecycle event table. It preserves the original approval identity when a different administrator confirms an externally completed transfer.

The migration inventory and release runbook now describe ten reviewed migrations. GitHub Actions now applies Migration 010 in both disposable PostgreSQL test paths instead of applying the draft. The active source Release Gate checks the latest active payout RPC definition.

**Verified CI evidence:** GitHub Actions Run #432, commit `4a41e7d13f2f5d17744d4a9829edfd4019737502`:
- static checks: success;
- migration source Release Gate: success;
- full-schema PostgreSQL Release Gate: success;
- payout maker-checker PostgreSQL lifecycle/RLS/concurrency job: success;
- full-schema runtime and concurrent settlement race: success.

The runtime race test confirms exactly one payer, one payout journal, and one paid transition. The disposable database also passed the full database Release Gate and duplicate-reference/authorization/rollback assertions.

**Remaining production boundary:** These are disposable CI databases, not the user's live Supabase database. Migration 010 intentionally fails closed if historical approved/paid/rejected payout rows do not have evidence-backed actor attribution. The target database's read-only legacy preflight has not been executed, and no owner-approved row disposition or independent production SQL/security review has been supplied. Therefore no live migration was applied and no payout was activated. This migration is not authorization to accept real funds or send payouts.
