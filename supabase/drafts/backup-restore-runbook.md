# Owner-run Supabase backup and isolated restore runbook

Status: **PREPARED — NOT EXECUTED**  
Project: TakiyaHub (project ref `sgtxegownblxckdxlmbs`)

## Purpose and safety

Prepare an off-site backup and prove restoration in an isolated environment before any future Live migration. This document contains no credentials.

- Supabase Free does not include automatic daily backups. Manual CLI export is the documented option.
- The default CLI dump excludes the definitions of Supabase-managed schemas such as `auth` and `storage`. However, the separate `data.sql` export **does include Auth data**, including `auth.users`, password hashes, MFA factor secrets, and active refresh tokens.
- Storage object bytes are not included in database backups and need a separate private export.
- The latest read-only check found zero `product_files` rows and zero objects in `takiya-product-files`. This does not prove other buckets or Auth are empty.
- Backup files are highly sensitive. Encrypt them, restrict access, and never commit or send them through chat.
- Do not upgrade, enable PITR, create a paid/cloud project, or purchase anything without separate approval.

Official references:
- https://supabase.com/kb/faqs/platform/free-plan-backups
- https://supabase.com/docs/guides/platform/backups
- https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore
- https://supabase.com/docs/guides/self-hosting/restore-from-platform
- https://supabase.com/docs/reference/cli/supabase-db-dump
- https://supabase.com/docs/guides/local-development/cli/migrating-to-v3

## 1. Owner prerequisites

This requires a computer (Windows/macOS/Linux), Supabase CLI 3.6.0 or later, Docker, and PostgreSQL client tools (`psql`). It cannot realistically be completed from the ChatGPT Android app alone.

1. Install the CLI, Docker, and `psql` from their official instructions.
2. Check installed versions and command syntax:
   ```sh
   supabase --version
   supabase db dump --help
   psql --version
   ```
3. Use CLI v3 syntax. Database commands target the local stack by default; `--remote=...` is required for the hosted source. Do not use deprecated `--db-url`, `--linked`, or `--local` flags.
4. In Supabase Dashboard, open the TakiyaHub project's Connect panel and obtain the database connection string. Use the direct connection, or Session pooler if the network does not support IPv6.
5. Set the connection string privately in the terminal as `SUPABASE_DB_URL`. Never paste it into chat, GitHub, screenshots, shell history, or a committed file. Prefer a temporary environment entry mechanism that does not write the secret to shell history.

Before dumping, verify that the connection string points to project ref `sgtxegownblxckdxlmbs`. Stop if it does not.

## 2. Export roles, schema, and data

Create a private folder outside the Git repository. After setting `SUPABASE_DB_URL` securely, run:

```sh
supabase db dump --remote="$SUPABASE_DB_URL" -f roles.sql --role-only
supabase db dump --remote="$SUPABASE_DB_URL" -f schema.sql
supabase db dump --remote="$SUPABASE_DB_URL" -f data.sql --use-copy --data-only -x storage.buckets_vectors -x storage.vector_indexes -x storage.buckets_analytics
```

Check each CLI `Target:` line names the intended TakiyaHub database. The CLI uses Docker to run `pg_dump` with Supabase-specific filtering; do not substitute raw `pg_dump`.

Then:
- Confirm all three files exist and are non-empty.
- Treat `data.sql` as highly sensitive: it contains Auth credentials material such as password hashes, MFA factor secrets, and active refresh tokens.
- Record file sizes, SHA-256 checksums, CLI version, UTC timestamp, and project ref in a private manifest.
- Encrypt the archive locally before copying it to an owner-controlled off-site location.
- Keep two encrypted copies in separate private locations. Never commit SQL files or archives to this repository.
- Do not send the files or credentials to ChatGPT.

If any command fails, stop. A partial export is not a successful backup.

## 3. Items requiring separate capture or reconfiguration

The database dump includes project-owned schemas such as `public`, their data, RLS policies, database functions and triggers, plus data in managed schemas including `auth` and `storage`. It does **not** include the managed schema definitions themselves.

Before calling the project backup complete:

- **Auth data:** included in `data.sql`; verify the restored `auth.users` count and recovery of password/MFA/session data in the isolated target. Keep the dump encrypted and access-restricted.
- **Auth/Storage custom policies and triggers:** separately inspect and preserve custom policies and triggers on managed-schema tables, such as `storage.objects` policies and custom triggers on `auth.users`. The official restore guide describes exporting the managed schema definitions and extracting only your own policies/triggers; never apply the full managed-schema dump to a target because Supabase services own those schemas.
- **Storage object bytes:** inventory every bucket and object count, then export required objects through a supported owner-controlled private method. Preserve bucket name, object path, content type, and relevant metadata; encrypt and checksum the export. Database backup contains Storage metadata, not object bytes.
- **Project configuration:** record required Auth settings, OAuth provider setup, SMTP, API/JWT keys, Edge Functions, secrets, Realtime publications, extensions, webhooks, custom domains, and other integrations for later manual reconfiguration. Do not copy production secrets into the disposable target.
- **Migration history:** if the isolated restore must retain migration history, follow the official guide's separate `supabase_migrations` schema/data export procedure. Do not alter the Live migration history.

The product bucket's zero-object count is not evidence that all buckets are empty.

## 4. Isolated restore rehearsal

Never restore into TakiyaHub production. Do not create a paid/cloud project without separate owner approval.

Use a disposable **Supabase-compatible self-hosted stack** with Docker, on a private local machine, and a compatible Postgres/Supabase version. A plain PostgreSQL instance is not a full Supabase restore target. The target must have no production traffic or production secrets. Follow the current official restore guide for its exact target version.

Before restoring:
- Enable the required extensions on the disposable target.
- Review and apply the official guide's default-privilege reset for the target's `public` schema before restoring. This prevents broader default grants on the target from making objects more accessible than they were on Live.
- Review the roles file for documented managed-role compatibility notes. Do not blindly alter production grants or roles.

For a fresh, empty, compatible target, the documented restore sequence is:

```sh
psql \
  --single-transaction \
  --variable ON_ERROR_STOP=1 \
  --file privileges.sql \
  --file roles.sql \
  --file schema.sql \
  --command 'SET session_replication_role = replica' \
  --file data.sql \
  --dbname "$RESTORE_DATABASE_URL"
```

Create `privileges.sql` with exactly these default-privilege reset statements from the official restore guide:

```sql
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated;
```

Apply this file to the disposable target only, never Live. Verify `RESTORE_DATABASE_URL` identifies the isolated target before running.

Then:
- Restore the selected custom Auth/Storage policies and triggers using the official extraction/review process; do not apply the raw managed-schema dump.
- Restore Storage object bytes separately; verify object counts, paths, content types, and access controls.
- Reconfigure only the required non-secret project settings on the disposable target. Keep production payment credentials, SMTP credentials, JWT secrets, and service-role secrets out of it.
- Verify migration inventory, key table row counts (including `auth.users`), constraints, indexes, RLS, grants, functions, and application-critical records.
- Record restore duration, errors, missing items, and checksums. Retain evidence before destroying the disposable target.

A successful SQL import alone is not a complete project restore. Auth/Storage custom policies, Storage bytes, Edge Functions, secrets, SMTP/provider settings, Realtime, and external integrations each need their own recovery checks.

## 5. Release-gate evidence checklist

- [ ] Correct project ref independently confirmed.
- [ ] Roles, schema, and data exports completed without errors.
- [ ] Files non-empty; SHA-256 checksums recorded.
- [ ] Encrypted off-site copies verified by the owner.
- [ ] Auth data included in `data.sql`; isolated `auth.users` count and recovery checks verified.
- [ ] Auth/Storage custom policies and triggers inventoried and separately preserved.
- [ ] Every Storage bucket inventoried; required object bytes separately exported and checksummed.
- [ ] Project configuration and integration recovery scope documented without exposing secrets.
- [ ] Restore completed in a compatible isolated disposable Supabase environment.
- [ ] Restored schema, data, RLS, grants, functions, Auth, Storage metadata/objects, and critical application paths verified.
- [ ] Recovery limitations and recovery time recorded.
- [ ] Owner signs off.

**Gate remains BLOCKED until applicable items are evidenced.** This runbook does not authorize Live migrations, migration-history repair, deployments, feature-flag changes, or paid services.
