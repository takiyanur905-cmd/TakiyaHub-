# Owner-run Supabase backup and isolated restore runbook

Status: **PREPARED — NOT EXECUTED**  
Project: TakiyaHub (sgtxegownblxckdxlmbs)

## Purpose and safety

Prepare an off-site backup and prove restoration in an isolated environment before any future Live migration. This document contains no credentials.

- Supabase Free does not include automatic daily database backups. Manual CLI export is the documented option.
- The CLI database dump excludes Supabase-managed schemas such as auth and storage. A default dump also excludes data and custom roles.
- Storage object bytes are not included in database backups and need a separate private export.
- The latest read-only check found zero product_files rows and zero objects in takiya-product-files. This does not prove other buckets or Auth are empty.
- Do not upgrade, enable PITR, create a cloud project, or purchase anything without separate approval.

Official references:
- https://supabase.com/kb/faqs/platform/free-plan-backups
- https://supabase.com/docs/guides/platform/backups
- https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore
- https://supabase.com/docs/reference/cli/supabase-status

## 1. Owner prerequisites

This requires a computer (Windows/macOS/Linux), current Supabase CLI, Docker, and PostgreSQL client tools (psql). It cannot realistically be completed from the ChatGPT Android app alone.

1. Install the CLI and Docker from their official instructions.
2. Check the installed CLI and command syntax:
   ```sh
   supabase --version
   supabase --help
   supabase db dump --help
   ```
3. Use current CLI v3 syntax. CLI v3 database commands target local by default; explicitly pass --remote for the hosted database. Do not use old --db-url or --linked examples.
4. In Supabase Dashboard, open the TakiyaHub project's Connect panel and obtain the database connection string. Prefer Session pooler if your network does not support IPv6.
5. Set the connection string privately in the terminal as SUPABASE_DB_URL. Never paste it into chat, GitHub, screenshots, shell history, or a committed file.

Before dumping, verify that the connection string points to project ref sgtxegownblxckdxlmbs. Stop if it does not.

## 2. Export roles, schema, and data

Create a private folder outside the Git repository. After setting SUPABASE_DB_URL securely, run:

```sh
supabase db dump --remote="$SUPABASE_DB_URL" -f roles.sql --role-only
supabase db dump --remote="$SUPABASE_DB_URL" -f schema.sql
supabase db dump --remote="$SUPABASE_DB_URL" -f data.sql --use-copy --data-only -x "storage.buckets_vectors" -x "storage.vector_indexes"
```

Check the CLI's Target line names the intended TakiyaHub database. Then:
- Confirm all three files exist and are non-empty.
- Record sizes, SHA-256 checksums, CLI version, UTC timestamp, and project ref in a private manifest.
- Encrypt the archive locally and copy it to an owner-controlled off-site location.
- Keep two private copies in separate locations. Never commit SQL files or archives to this repository.
- Do not send files or credentials to ChatGPT.

If any command fails, stop. A partial export is not a successful backup.

## 3. Separate Auth and Storage backup

The SQL files above do not include Auth-managed data or Storage object bytes.

Before calling the project backup complete:
- Inventory every Storage bucket and object count.
- Export required Storage objects through an owner-controlled supported private method. Preserve bucket, object path, content type, and relevant metadata; encrypt and checksum the export.
- Establish a separate Auth recovery/export plan using supported Supabase Auth tooling. Do not assume the public-schema dump contains Auth users, password hashes, identities, MFA factors, or sessions.
- Document what cannot be exported/restored (such as active sessions or provider-side configuration) and how it will be recovered.

The product bucket's zero-object count is not evidence that all buckets are empty.

## 4. Isolated restore rehearsal

Never restore into TakiyaHub production. Do not create a paid/cloud project without separate owner approval.

Use a disposable local Supabase/PostgreSQL environment or another explicitly approved isolated target. It must have no production traffic or production secrets. Follow the current official restore guide for the chosen target type.

For a fresh, empty Supabase-compatible target, the documented manual restore shape is:

```sh
psql \
  --single-transaction \
  --variable ON_ERROR_STOP=1 \
  --file roles.sql \
  --file schema.sql \
  --command 'SET session_replication_role = replica' \
  --file data.sql \
  --dbname "$RESTORE_DATABASE_URL"
```

- Set RESTORE_DATABASE_URL only to the isolated target. Verify target identity before running.
- Review the official restore guide's default-privilege precautions and the target's defaults; do not blindly run production privilege SQL.
- Restore Storage objects separately; verify object counts, paths, content types, and access controls.
- Verify migration inventory, critical table counts, constraints, indexes, RLS, grants, functions, and application-critical records.
- Record restore duration, errors, missing items, and checksums. Retain evidence before destroying the disposable target.

A successful SQL import alone is not a complete project restore. Auth, Storage, Edge Functions, secrets, SMTP/provider settings, and external integrations need separate recovery checks.

## 5. Release-gate evidence checklist

- [ ] Correct project ref independently confirmed.
- [ ] Roles, schema, and data exports completed without errors.
- [ ] Files non-empty; SHA-256 checksums recorded.
- [ ] Encrypted off-site copy verified by the owner.
- [ ] Every Storage bucket inventoried; required object bytes separately exported and checksummed.
- [ ] Auth recovery scope documented and tested where supported.
- [ ] Restore completed in an isolated disposable environment.
- [ ] Restored schema, data, RLS, grants, functions, Storage, and critical application paths verified.
- [ ] Recovery limitations and recovery time recorded.
- [ ] Owner signs off.

**Gate remains BLOCKED until applicable items are evidenced.** This runbook does not authorize Live migrations, migration-history repair, deployments, feature-flag changes, or paid services.
