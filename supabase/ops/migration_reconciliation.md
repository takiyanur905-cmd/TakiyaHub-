# Live migration identity reconciliation packet

Status: read-only evidence and clone-test procedure. This packet is not a migration approval and contains no production connection string or credentials.

## Current known inventory

The canonical Live project `sgtxegownblxckdxlmbs` was read-only inventoried on 2026-12-28: 41 rows in `supabase_migrations.schema_migrations`. The candidate branch contains 46 migration SQL files. The difference is not safely explained by count alone: five Live version/name pairs do not match current repository filenames, and three candidate migrations are not applied on Live.

### Five Live history entries with different repository filename versions

| Live recorded version / name | Candidate repository filename | Existing source comparison |
|---|---|---|
| `20261225141201_product_file_content_validation` | `20261225160000_product_file_content_validation.sql` | Guard structure differs only in nesting: candidate wraps the same publication check in an outer condition. Guarded query and exception are otherwise the same. This is source-level semantic review, not a database replay proof. |
| `20261225141206_portpos_payment_attempts` | `20261225160001_portpos_payment_attempts.sql` | SQL token streams match after comments/whitespace normalization; formatting only. |
| `20261228075553_tighten_product_file_mime_allowlist` | `20261225170718_tighten_product_file_mime_allowlist.sql` | Byte-for-byte identical. |
| `20261228075554_restore_private_product_file_read_policy` | `20261227120000_restore_private_product_file_read_policy.sql` | Byte-for-byte identical. |
| `20261228075556_item_scoped_digital_access_grant` | `20261228140000_item_scoped_digital_access_grant.sql` | Byte-for-byte identical. |

The source comparisons above were previously recorded from a read-only Live/catalog review. Reconfirm them against a fresh, access-controlled backup/restore before any rollout decision. Do not rename files merely to make version strings line up.

### Candidate migrations absent from Live history at last read-only inventory

1. `20261225170000_atomic_portpos_ipn_finalization.sql`
2. `20261228150000_lock_submitted_digital_storage.sql`
3. `20261228170000_fail_closed_product_file_malware_scan_gate.sql`
4. `20270101090000_manual_bkash_nagad_payment.sql` (new manual-payment candidate; applied to free Staging only on 2026-12-31; not applied to Live)
5. `20270101090500_manual_payment_server_kill_switch.sql` (server-side feature gate; applied to free Staging only on 2026-12-31; not applied to Live)

These are candidate-only changes. Their absence from the Live history does not by itself prove they are safe to apply.

## Read-only Live inventory query

Run only in a read-only SQL session against the canonical project, and export the result to a protected local file. Never paste credentials or customer data into GitHub or chat.

```sql
select
  version::text as version,
  name
from supabase_migrations.schema_migrations
order by version, name;
```

Record the query timestamp, project ref, row count, and exported file checksum in the private release evidence log. Do not include database URLs, passwords, tokens, SQL statement bodies containing secrets, or personal data.

## Required restored-clone procedure

The purpose is to prove what the supported migration tooling would do with the exact Live baseline—not to edit Live history.

1. Obtain a full, recoverable backup through the supported Supabase backup/export path. Record backup timestamp, project ref, schema version, and integrity checksum in a private evidence log.
2. Restore that backup into an isolated local PostgreSQL/Supabase environment or an explicitly approved non-production clone. Never reset or restore over the canonical project.
3. Confirm the restored clone's migration ledger contains the same 41 version/name rows as the captured read-only inventory. Compare the full ordered pair set, not only the count.
4. Compare the restored schema catalog to the captured Live catalog for relevant extensions, schemas, tables, columns, indexes, constraints, triggers, functions, grants, RLS policies, and Storage metadata. Resolve any restore omissions before proceeding.
5. In a disposable copy of the restored clone, use the supported Supabase CLI workflow to inspect migration status and dry-run/plan if the installed CLI version supports it. Record the exact CLI version and command output. Do not use undocumented flags or edit `supabase_migrations.schema_migrations`.
6. Reconcile each of the five filename/version pairs to the actual restored SQL content. For byte-identical mappings, verify checksums. For the two reviewed differences, run a database-level equivalence check or have an independent PostgreSQL reviewer sign off on the exact behavior and dependencies. If equivalence cannot be proved, stop.
7. Apply the three candidate-only migrations to a fresh disposable copy in dependency order: atomic PortPos finalizer; submitted-listing Storage policy lock; malware evidence gate. Stop on the first error. Do not skip or mark a migration as applied.
8. Run all repository database/runtime/API tests against that clone, then compare before/after catalogs and data invariants. Specifically verify no payment/ledger duplication, no unintended row/object deletion, effective Storage policy OR behavior, malware evidence ACL/invalidation, and unchanged disabled feature flags.
9. Destroy only the disposable test copy after retaining sanitized logs and checksums. Keep the original restored baseline immutable for repeatability.
10. Have an independent reviewer sign the migration map, replay result, rollback/forward-correction plan, and backup-restore evidence. Obtain separate owner approval before any production rollout.

## Stop conditions

Stop if backup integrity/restore cannot be proven, the 41-row history set differs, a migration version is duplicated or missing, any file content cannot be mapped, the CLI proposes unexpected DDL or history edits, clone replay fails, catalog diff contains unexplained changes, a test touches an external provider, or the independent reviewer cannot sign off.

Never:
- run `supabase db push` against the canonical Live project during reconciliation;
- run `supabase migration repair`, manually insert/delete/update migration-history rows, rename historical migration files, or replay SQL manually on Live;
- use the canonical project as a test target;
- restore a backup over the canonical project;
- activate checkout, refunds, payouts, seller uploads, or buyer digital-file transfer as part of this exercise.

## Evidence status at this update

- Last known Live inventory: 41 rows, captured read-only on 2026-12-28.
- Candidate migration files: 44 at the prior branch inventory.
- Five mappings: source comparisons recorded as above; no restored-clone replay evidence yet.
- Three candidate-only migrations: not applied to Live at last check.
- No backup restore, clone replay, CLI migration application, Live DDL, or migration-history edit was performed by this documentation update.


## Fresh Live ledger recheck — 2026-12-29 (read-only)

- Supabase project status returned `ACTIVE_HEALTHY`, Postgres `17.12.0.010`, region `ap-southeast-1`.
- The connected read-only migration inventory returned exactly 41 rows.
- Candidate allowlist parsing returned exactly 44 migration filenames.
- Exact version/name comparison found five Live rows whose version/name pair is absent from the candidate allowlist, corresponding to the five mappings above. It also found eight candidate version/name pairs absent from Live: the five renamed/re-versioned repository counterparts plus the three genuinely candidate-only migrations listed above.
- Therefore the exact delta is **5 existing Live version/name pairs requiring content mapping + 3 new candidate migrations**, not eight new SQL changes.
- No migration was applied, repaired, renamed, or replayed. No Live schema, table, policy, function, Storage object, or feature flag was changed.

## Backup/restore feasibility check — 2026-12-29

The current Supabase-supported CLI path is documented at:
- https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore
- https://supabase.com/docs/guides/self-hosting/restore-from-platform

The documented logical-export sequence uses the Supabase CLI and Docker-backed `pg_dump` filtering:

```sh
supabase db dump --remote="$CONNECTION_STRING" -f roles.sql --role-only
supabase db dump --remote="$CONNECTION_STRING" -f schema.sql
supabase db dump --remote="$CONNECTION_STRING" -f data.sql --use-copy --data-only \
  -x storage.buckets_vectors -x storage.vector_indexes -x storage.buckets_analytics
```

A supported restore requires a separate isolated Supabase/Postgres target, `psql`, compatible Postgres/extensions, carefully reconciled default privileges, and additional handling for policies/triggers on platform-managed `auth` and `storage` schemas. The platform-to-self-hosted guide explicitly notes that Storage objects, Edge Functions, Vault secrets, and some Auth/Storage custom policies/triggers are not automatically restored by the basic database dump. Therefore a successful SQL restore alone is not yet proof that this marketplace's complete runtime baseline has been cloned.

**Sensitive backup handling:** the documented data dump can contain Auth password hashes, MFA secrets, and active refresh tokens. Treat all dump files as credentials: keep them out of GitHub, chat, issue comments, and ordinary logs; restrict filesystem permissions; encrypt at rest; and securely remove temporary copies after the approved test. Do not export production data into an environment without a verified private storage and cleanup plan.

**Execution preflight result:** this assistant's current execution container has Node.js and Python, but no Docker/Podman, Supabase CLI, or `psql` executable available. No backup was requested or downloaded, no connection string/password was accessed, and no restore was attempted. Consequently, a faithful restored-clone replay cannot be performed in this runtime today. Do not substitute the existing PostgreSQL 16 CI fixtures or the successful `supabase db reset` workflow for a restored copy of the Live Postgres 17 baseline.

**Safe next route:** provision no paid resource and create no hosted branch. First establish an approved, private local environment with Docker, Supabase CLI (record exact version), `psql`, enough encrypted disk space, and a verified cleanup method. Then obtain a fresh backup through the documented supported path, restore it to an isolated local Supabase stack matching Postgres 17 and required extensions, separately reconcile custom Auth/Storage policies/triggers and required metadata, verify the exact 41-row ledger, and only then make a second disposable copy for candidate migration replay. If any of these requirements cannot be met, stop and obtain an independent database operator's supported restore procedure rather than improvising.

This feasibility check is documentation-only. It did not access or modify Live database contents, take a backup, create a clone, apply migrations, or change feature flags.
## Candidate-only migration dependency and rollback review (2026-12-29)

Reviewed the three unapplied SQL files against their existing Live prerequisites, related Edge Function handlers, and disposable SQL runtime tests. This is an internal source review, not independent sign-off or restored-clone execution.

### Dependency order and prerequisite map

| Order | Candidate migration | Required objects / caller | Expected effect |
|---|---|---|---|
| 1 | 20261225170000_atomic_portpos_ipn_finalization.sql | Existing portpos_payment_attempts, payment_records, and record_verified_order_payment(uuid,text,text,bigint,bigint,text); server-side portpos-payment IPN handler | Adds the service-role-only atomic finalizer. No new table or existing-row rewrite. |
| 2 | 20261228150000_lock_submitted_digital_storage.sql | Existing products, profiles, storage.objects, and current seller policy names | Replaces the two broad seller upload/delete policies; preserves the stricter separate policies. No object or product-row rewrite. |
| 3 | 20261228170000_fail_closed_product_file_malware_scan_gate.sql | Existing product_files, product_file_content_validations, Storage object metadata, and candidate scanner/download handler | Adds malware evidence table, validated recorder RPC, and Storage mutation invalidation trigger. No backfill or scanner deployment. |

The malware migration specifically depends on the established trusted content-validation evidence (product_file_content_validations including object id and update timestamp). Current Live inventory/source mapping indicates that prerequisite is already present. It must not be replaced by a filename-only assumption during clone verification. The download handler also depends on the existing item-scoped entitlement/access-grant contract; the candidate does not introduce that prerequisite.

### Transaction and failure boundaries

- All three SQL files explicitly use BEGIN / COMMIT. A SQL error before commit should roll back that migration's transactional DDL/DML; actual PostgreSQL-version clone replay must still verify this behavior and lock impact.
- Migration 1 installs one function and its grants/comment. Its runtime call combines the existing payment/ledger RPC and attempt state update in one database transaction. A failed ledger posting must leave the order, payment, journal, and attempt unchanged. After a successful callback commits, do not drop the finalizer as rollback: payment and balanced ledger remain, while the callback retry/idempotency path would be removed. Use a reviewed forward correction only.
- Migration 2 is policy-only. A failed transaction should retain the previous policy set; a successful apply intentionally removes the permissive pending-review upload/delete path. Restoring the old broad predicates is not an acceptable rollback because it reopens the submitted-listing vulnerability. Validate effective policies and real Storage API behavior after apply.
- Migration 3 creates new evidence structures and a trigger. After scan evidence has been recorded, dropping the table/function/trigger would remove the download safety gate or stop invalidation. Do not down-migrate after attestations exist. Before any evidence exists, rollback still requires coordinated download-handler/flag review and an isolated test; it is not an automatic production recovery.
- The third migration's trigger invalidates evidence on Storage UPDATE or DELETE. Recorder and download checks both bind evidence to the exact Storage object id and updated_at; runtime tests must prove replacement/update invalidation and that no stale signed URL/grant is produced.

### Required clone replay assertions

1. Restore a verified isolated Postgres 17/Supabase baseline; reconcile all 41 migration ledger pairs and relevant Auth/Storage policies/triggers before replay.
2. Capture the pre-replay schema/policy/function/grant inventory and confirm prerequisite RPC/table definitions.
3. Replay migration 1 alone; run the PortPos atomic SQL fixture, duplicate callback concurrency test, exact invoice/amount/currency mismatch tests, forced ledger failure rollback test, and verify one balanced Seller NET journal only.
4. Replay migration 2 alone; inspect all effective INSERT/UPDATE/DELETE policies, then use the real Storage HTTP API to prove draft/rejected seller operations work and pending_review/published/cross-seller/buyer/anonymous operations are denied.
5. Replay migration 3 alone; run the malware database runtime test, scanner worker tests, and download handler tests. Verify direct DML denial, wrong JWT claim denial, exact-object/hash/size/MIME binding, stale evidence rejection, Storage mutation invalidation, scanner outage fail-closed, and that the handler records access grant before issuing a short-lived URL.
6. After each migration, capture schema diff, grants, policies, triggers, row counts, and migration ledger. Stop on the first mismatch; never continue to the next migration after a failed assertion.

### Review outcome and limitations

No source-level dependency cycle or prerequisite absence was identified in the reviewed code paths. The dependency order above is suitable as a proposed clone test order, not production authorization. The PortPos path still lacks a real provider sandbox callback; the Storage policy path still lacks hosted API acceptance; the scanner still has no deployed private host, secrets, egress controls, or monitoring. No restored clone, backup, replay, dry-run, or Live DDL was performed in this step. The execution environment still lacks Docker/Podman, Supabase CLI, and psql. PR remains Draft/unmerged, and transaction/digital transfer flags remain off.


## CI PostgreSQL major-version compatibility gap — 2026-12-29

A read-only review of `.github/workflows/quality.yml` confirms that the repository's PostgreSQL-backed jobs currently use the `postgres:16` service image, including the full-schema release gate. That gate applies the candidate malware-evidence migration and runs `supabase/tests/product_file_malware_scan_runtime.sql`; the dedicated PortPos and Storage database/API tests also run in disposable CI infrastructure. The previously recorded green CI therefore demonstrates the tested behavior on the configured CI baseline, PostgreSQL 16—not on the canonical Live major version.

The Live project metadata reports PostgreSQL `17.12.0.010`. PostgreSQL major-version compatibility must be closed before a production migration decision:

1. Preserve the existing PostgreSQL 16 checks; do not replace them with a single version.
2. Add a separate PostgreSQL 17 disposable compatibility run for the three candidate-only migrations and their focused SQL runtime suites, using a supported Postgres 17 image and the same reviewed fixtures.
3. Verify the actual extension/function/role stubs used by the fixtures are compatible; a plain PostgreSQL 17 container is not a substitute for the restored Supabase baseline.
4. After a verified private Live backup is restored to an isolated Supabase/Postgres 17 environment, repeat the exact migration replay and catalog/policy/grant comparisons described above.
5. Record separate results for PostgreSQL 16 CI, PostgreSQL 17 synthetic compatibility, and the restored Live clone. Do not combine them into one “passed” claim.

No workflow was modified and no new PostgreSQL 17 test was run in this documentation review. Existing CI green results remain tied to their recorded code SHA and PostgreSQL 16 environment. This gap does not authorize a Live migration, feature-flag change, or PR merge.


## PostgreSQL 17 synthetic CI matrix — 2026-12-29

The existing `full-schema-postgres-release-gate` now runs as a two-version GitHub Actions matrix: PostgreSQL 16 and PostgreSQL 17. The PostgreSQL 16 leg is preserved; the PostgreSQL 17 leg runs the same disposable full-schema bootstrap, migration sequence, and SQL runtime assertions, including the candidate malware-evidence migration and its exact-object/invalidation test. This is a CI-only change on the release candidate branch; it does not touch Live Supabase.

**Scope boundary:** this is a synthetic PostgreSQL 17 compatibility run using the repository's existing Supabase catalog stubs. It is not a restored Live clone and does not prove all three candidate-only migrations. The full-schema job currently does not include a dedicated PortPos atomic-finalizer fixture/runtime test, and it does not apply the submitted-listing Storage-lock migration (the existing Storage runtime fixture intentionally tests the earlier policy behavior). Those two paths remain explicitly unverified on PostgreSQL 17 until their correct isolated fixtures are added. Do not describe the matrix as complete validation of all candidate-only migrations.

The workflow change is commit `e1ff7d4e5e1c8d81c1ae0a673b253f4b1035bc92`. A passing result must be read from the Actions run attached to that exact head commit; no PostgreSQL 17 result is claimed by this documentation entry. The restored Live Postgres 17 clone procedure above remains mandatory before any production migration decision.


## PostgreSQL 17 PortPos atomic-IPN matrix — 2026-12-29

The dedicated `portpos-payment-attempts-postgres` job now runs its existing isolated fixture, actual Seller NET accounting migration, atomic PortPos finalizer migration, idempotency/mismatch/rollback/ACL assertions, and concurrent duplicate-IPN ledger race on both PostgreSQL 16 and 17. This closes the earlier gap where the dedicated PortPos release gate ran only on PostgreSQL 16. The separate full-schema 16/17 matrix remains unchanged.

This is still a synthetic disposable PostgreSQL fixture, not a restored Live Supabase clone. It validates the PortPos finalizer path on PostgreSQL 17 but does not validate hosted provider callbacks, real payment settlement, or production configuration.

**Storage-lock coverage clarification (2026-12-29):** the submitted-listing Storage-lock migration is intentionally outside the PostgreSQL full-schema matrix, but it is not without runtime coverage. The separate `product-storage-api-integration` job starts a disposable local Supabase stack, runs `supabase db reset` (which applies the repository migration set, including `20261228150000_lock_submitted_digital_storage.sql`), then executes `scripts/test-product-storage-api.mjs` against the real local Storage HTTP API. That test verifies seller draft upload, denies post-submission upload and deletion while checking the object remains, then checks cross-seller, buyer, anonymous, private-read and MIME boundaries. This is a separate Supabase Storage API integration path, not a PostgreSQL 16/17 matrix leg and not a restored Live clone. Its exact-head CI result must be green before claiming this runtime coverage passed.

Workflow change commit: `ea55aa0de13fb2b3edf63dabbfcfadbf75b0230e`. The exact-head PostgreSQL 16 and 17 PortPos jobs have now both completed successfully in run `52360802129`; hosted provider callbacks, real payment settlement, and production configuration remain unverified.


## Fresh Live migration-ledger reconciliation — 2026-12-31

A new read-only check was performed against the canonical Live project `sgtxegownblxckdxlmbs`:

- `list_migrations` returned 41 rows on the repeated verification.
- A direct read-only SQL aggregate against `supabase_migrations.schema_migrations` returned 41 total rows, 41 distinct (version, name) pairs, and zero rows with a null version or name.
- The ordered ledger was independently fetched in two bounded SQL pages (first 20 rows, then the remaining 21); the page boundaries cover all 41 rows.
- One earlier `list_migrations` response in the same audit returned 40 rows. The repeated API response and direct SQL aggregate both returned 41. Treat that single 40-row response as an incomplete read result; do not infer a missing migration, duplicate, or database change from it.
- No duplicate ledger pair or null key was found. No migration was applied, repaired, renamed, replayed, or edited. No Live schema, Storage policy, feature flag, or data was changed.

**Reconciliation status:** the current Live ledger count is now consistently evidenced as 41. This closes only the row-count discrepancy. It does not replace the full restored-clone verification, exact five filename/content mappings, replay of the three candidate-only migrations on a disposable restored clone, catalog/policy comparison, or independent reviewer signoff. The 2026-12-28/29 mapping and restore requirements above remain in force.


## Manual bKash/Nagad candidate migration — 2026-12-31

The candidate branch adds `20270101090000_manual_bkash_nagad_payment.sql` as a fourth migration absent from the Live 41-row ledger. It is a new feature migration, not a historical Live migration mapping. It creates a customer-owned submission table, a customer RPC that records only an unverified reference, and a service-role-only review RPC that requires an active Admin identity and atomically invokes the existing Seller NET payment journal on approval.

The migration was applied only to the existing free Staging project after the three previously listed candidate migrations. The staging migration ledger recorded the new migration, and read-only checks confirmed the table, customer submission RPC ACL, service-only review RPC ACL, table read-only grants, RLS and unique reference index. It has not been applied to Live. The public browser config keeps `manualPaymentEnabled=false`; the review Edge Function is not deployed to Staging or Live.

The new migration is intentionally included in the repository's reviewed candidate-file allowlist so the inventory check distinguishes it from an accidental/unreviewed SQL file. This does not mean it is approved for Live, included in the 41-row historical mapping, or authorized for production application. It still requires PostgreSQL 17 runtime CI, independent review, a verified full backup/restore and a separate owner release decision.


The follow-up `20270101090500_manual_payment_server_kill_switch.sql` adds a database-owned singleton settings row defaulting to disabled. Customer submission RPCs now reject all submissions unless the server-side row records an enabled feature, verified business receiving accounts, both receiver numbers, and a reviewed provider-terms timestamp. Client-side config flags alone cannot enable submission. The settings table has no anon/authenticated grants; only service_role can administer it. The PostgreSQL 17 runtime fixture first proves the default-disabled rejection, then turns the settings on with synthetic test numbers solely inside the disposable CI database before testing the approved path. Staging settings remain disabled and no receiver numbers are stored there.
