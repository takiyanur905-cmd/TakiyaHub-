# Live migration identity reconciliation packet

Status: read-only evidence and clone-test procedure. This packet is not a migration approval and contains no production connection string or credentials.

## Current known inventory

The canonical Live project `sgtxegownblxckdxlmbs` was read-only inventoried on 2026-12-28: 41 rows in `supabase_migrations.schema_migrations`. The candidate branch contains 44 migration SQL files. The difference is not safely explained by count alone: five Live version/name pairs do not match current repository filenames, and three candidate migrations are not applied on Live.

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
