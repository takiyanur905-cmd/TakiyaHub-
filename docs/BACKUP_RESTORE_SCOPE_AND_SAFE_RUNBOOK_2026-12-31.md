# TakiyaHub Backup and Restore Scope — 2026-12-31

Status: planning/runbook only. No backup, restore, download, or production operation was performed.

## Why a database dump alone is not a complete recovery package

The current official Supabase platform-to-self-hosted restore guide states that database dumps include user schemas/data and Auth/Storage data, but do not automatically restore every platform-managed service definition or external object. These require separate handling:

- Storage object bytes (bucket metadata is not the object payload).
- Custom policies and triggers added to the Auth and Storage schemas.
- Edge Functions and required configuration/secrets.
- Auth provider settings, SMTP/email configuration, JWT/API keys, custom domains and project-level settings.
- Cron jobs and Vault secrets where used.
- Realtime and other integration settings where used.

The dump can contain password hashes, MFA factor secrets, and active refresh tokens. Treat all dump files as production credentials/data: encrypt at rest, restrict access, never commit to Git, never attach as ordinary CI artifacts, and securely delete temporary plaintext copies after verified recovery.

Official references:
- https://supabase.com/docs/guides/self-hosting/restore-from-platform
- https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore
- https://supabase.com/docs/guides/local-development/restoring-downloaded-backup

## Required recovery package

| Component | Required capture | Verification |
|---|---|---|
| PostgreSQL roles/schema/data | Supabase-supported logical dump using CLI; roles, schema, data separated as documented | Successful restore into isolated PostgreSQL 17/Supabase environment; compare key row counts, extensions, grants, policies, functions, triggers, and migration ledger |
| Auth and Storage custom definitions | Separately capture and review custom policies/triggers on auth and storage; do not restore platform-owned schema definitions wholesale | Compare definitions against Live; apply only reviewed custom definitions to disposable clone; test actual Auth and Storage behavior |
| Storage object bytes | Export each relevant bucket actual object bytes using an approved supported method | Compare object keys, byte sizes, hashes, MIME metadata and access controls; verify private bucket behavior |
| Edge Functions | Export exact deployed source/version and dependency/config metadata | Deploy only to isolated clone/staging; test with non-production secrets |
| Secrets and project settings | Inventory required secret names and settings, never write secret values into Git or this document | Re-enter secrets through secure project settings; verify each integration independently |
| Auth provider/email settings | Record provider enablement, redirect URLs, SMTP sender/config requirements, session/security settings | Synthetic signup, confirmation, recovery, sign-in, refresh and expiry tests |
| Cron/Vault/Realtime | Inventory if enabled and capture supported definitions/config separately | Confirm no production jobs or external side effects are triggered during restore tests |
| Backup integrity | Encrypted archive, SHA-256 manifest, timestamp, project reference, Postgres version, operator and access log | Decrypt only in isolated controlled environment; verify checksums before restore |
| Recovery proof | Restore log, failures and resolutions, catalog diff, row-count comparison, Storage object comparison | Independent reviewer signs exact snapshot and restore evidence |

## Safe no-cost execution constraints

- Do not create a Supabase hosted branch or project for this work without a fresh cost quote and explicit approval.
- A local disposable environment or securely controlled ephemeral runner may be considered only after verifying the exact runner, CLI, Docker/container runtime, PostgreSQL 17 image, encrypted output handling, retention, and secret-access controls.
- GitHub Actions runner availability does not by itself establish that a safe backup pipeline exists. Do not place production database passwords, service-role keys, or decrypted dumps in repository files, workflow logs, ordinary artifacts, or pull-request-accessible contexts.
- Do not use Google Colab or an unreviewed third-party service for production Auth/Storage dumps or object payloads.
- If no secure execution environment and encrypted destination are available, stop before export. Do not create a plaintext backup on an uncontrolled device.

## Proposed staged execution

1. Inventory exact project Postgres version, enabled extensions, buckets/object counts, custom Auth/Storage policies and triggers, Edge Functions, Cron/Vault/Realtime use, and project-level Auth/email settings using read-only sources.
2. Confirm an approved no-cost execution environment and encrypted destination before accessing production credentials or exporting user data.
3. Capture a consistent backup package using current official Supabase instructions and preserve the exact snapshot timestamp/version.
4. Restore into a disposable PostgreSQL 17/Supabase environment, then separately restore reviewed custom Auth/Storage policies/triggers and required service configuration.
5. Transfer Storage object bytes separately and compare key/size/hash/MIME/access metadata.
6. Verify the 41-row migration ledger, all migration mappings, schema/catalog diffs, key table counts, grants/RLS, functions, triggers, Auth flows, Storage isolation, and Edge Function behavior.
7. Only after independent review, replay the three candidate-only migrations on a second disposable clone and retain logs/diffs.
8. Securely destroy temporary plaintext dumps and credentials after the approved retention window.

## Stop conditions

Stop if any dump component is missing, object hashes/counts differ, Auth/Storage custom policy or trigger definitions cannot be identified, the restore changes privileges unexpectedly, secrets are exposed, a paid service is required, or any restore/migration step would touch Production.

## Current state

No backup or restore has been executed. No production database, storage, auth setting, edge function, secret, payment setting, migration ledger, or feature flag was changed.


## Important CLI scope correction (verified against current official docs)

The Supabase CLI `db dump` is not a complete platform backup. The CLI reference explicitly says it runs `pg_dump` while excluding Supabase-managed schemas including `auth`, `storage`, and extension-created schemas. Its default dump also omits data and custom roles unless the documented `--data-only` and `--role-only` options are used. The official CLI migration guide separately exports roles, schema, and data, and warns that Vault secrets are not included; any Vault export is plaintext and must be protected accordingly.

Therefore, do not assume the standard CLI dump captures Auth users, Storage metadata, or Storage object bytes. Capture and restore these components only through separately verified supported procedures. This is a mandatory scope check before declaring any backup complete.

References:
- https://supabase.com/docs/reference/cli/supabase-config (CLI `db dump` excludes managed auth/storage/extension schemas and default omits data/custom roles)
- https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore (roles/schema/data export commands; Vault secrets excluded)

## GitHub-hosted runner decision — not approved for production export yet

GitHub's security documentation states that any repository user with write access can read repository secrets; secret redaction is not guaranteed for transformed values; and a compromised runner can expose secrets. A runner job that executes PR-controlled code or mutable third-party actions while holding production database credentials is not acceptable for this backup.

A future GitHub-hosted runner design would require, at minimum: a manually dispatched workflow from a trusted protected branch; environment-level required reviewer approval for secrets; no checkout or execution of PR/head-branch code; least-privilege, short-lived credentials where supported; all actions pinned to reviewed immutable commit SHAs; no plaintext dump in logs/artifacts; client-side encryption before any output leaves the ephemeral runner, with the decryption key kept off-runner; and a separate verified secure destination with retention/access controls. Even these controls require independent review before use.

Current decision: do not add a credential-bearing backup workflow, do not create GitHub secrets for Production DB access, and do not export Production data to GitHub Actions. No such workflow was created or run.


## Live read-only inventory snapshot — 2026-12-31

This section records metadata-only observations from the TakiyaHub Live project. No object bytes, Auth records, secret values, or customer document contents were read or exported.

- Project is `ACTIVE_HEALTHY` on PostgreSQL `17.12.0.010`.
- Installed extensions observed: `pg_stat_statements 1.11`, `pgcrypto 1.3`, `plpgsql 1.0`, `supabase_vault 0.3.2`, and `uuid-ossp 1.1`.
- `http`, `pg_net`, and `pg_cron` are not installed in `pg_extension`; `cron.job` is absent. No cron job export is currently indicated by this database inventory.
- `vault.secrets` contains 0 rows. Vault remains part of the recovery scope because the extension is installed; verify again at the actual snapshot time.
- Private buckets observed: `seller-application-documents` (2 objects) and `takiya-product-files` (0 objects). The two seller-application documents are private user-submitted files; their bytes and metadata must be included in a separately protected Storage backup and hash comparison. Do not read or expose their contents as part of inventory.
- `auth.users` contains 2 accounts. Do not export user rows to logs, GitHub, or ordinary artifacts.
- Two active JWT-verified Edge Functions were listed: `download-digital-product` and `process-account-deletion`. Capture exact source, version, configuration names, and required secrets separately; do not copy secret values into this document.
- Read-only catalog inspection found Auth/Storage policies on `storage.objects` and non-internal triggers on Auth/Storage relations. Preserve the exact policy and trigger definitions for review; classify platform-managed versus project-owned objects before restoring. In particular, `on_auth_user_created_takiyahub` and `submitted_digital_product_storage_immutable` require explicit project-owned trigger review.
- The current Supabase changelog notes that new `http` extension installations are placed in the `extensions` schema. It is not currently installed here, so this is not a present extension migration blocker; still inspect migration references before any future restore or extension enablement.

This inventory is not a backup, restore test, or proof that every platform setting has been captured. Counts can change; repeat at the consistent snapshot point.



## Live Auth/Storage policy and trigger review — 2026-12-31

Read-only catalog capture was completed against the Live project after the metadata inventory above. No policy, trigger, function, or privilege was changed.

### RLS policy inventory

- No policies were returned for the inspected `auth` schema.
- Nine policies were returned for `storage.objects`; all target `authenticated`, and none target `anon`:
  - `seller_app_docs_read` — SELECT from the private `seller-application-documents` bucket for the owner's folder or an active admin (via `is_admin()`).
  - `seller_app_docs_insert` — INSERT into that bucket only when the first path segment is the caller's UID and the second segment identifies that caller's pending application.
  - `seller_app_docs_delete` — DELETE under the same owner/application/pending constraints.
  - `takiyah_private_read` — SELECT from `takiya-product-files` for a product owned by the caller or an active admin.
  - `takiyah_private_insert` — INSERT only for the caller's own digital-file product in draft/rejected status and an active seller profile.
  - `takiyah_private_update` — UPDATE only for the caller's own product in draft/rejected status and an active seller profile; both USING and WITH CHECK are present.
  - `takiyah_private_delete` — DELETE only for the caller's own product in draft/rejected status and an active seller profile.
  - `takiyah_private_seller_upload` — INSERT for the caller's own digital-file product in draft/pending_review/rejected status and an active seller profile.
  - `takiyah_private_seller_delete` — DELETE for the caller's own digital-file product in draft/pending_review/rejected status and an active seller profile.
- These are permissive policies. PostgreSQL combines applicable permissive policies with OR semantics. In particular, the two product-bucket DELETE policies intentionally or unintentionally create a union of their status scopes; verify this behavior with isolated owner/non-owner tests before enabling seller uploads. The product bucket currently had 0 objects, so the inventory did not exercise object-level access.
- Seller application document access is similarly owner-folder and application-status constrained for write/delete; read also permits `is_admin()`. The bucket had 2 objects, but no object bytes were accessed.

### Auth/Storage trigger classification

Project-owned triggers identified:
- `auth.users.on_auth_user_created_takiyahub` — AFTER INSERT; calls `public.handle_new_user()`.
- `storage.objects.submitted_digital_product_storage_immutable` — BEFORE UPDATE OR DELETE; calls `public.prevent_submitted_digital_product_storage_mutation()`.

Platform-managed Storage triggers also appeared in the catalog and must not be copied/restored as project customizations:
- On `storage.buckets`: `enforce_bucket_name_length_trigger`, `enforce_versioning_status_transition`, `protect_active_lifecycle_states`, `protect_bucket_control_insert`, `protect_bucket_control_update`, `protect_bucket_control_update_role`, `protect_buckets_delete`, `wake_lifecycle_on_policy_write`, `wake_lifecycle_on_versioning_enable`.
- On `storage.objects`: `protect_objects_delete`, `update_objects_updated_at`.

### Project-owned trigger function review

- `public.handle_new_user()` is SECURITY DEFINER with an empty search_path and inserts only the new Auth UID plus the display_name value into the fully qualified `public.profiles` table. Its EXECUTE privilege was not granted to `anon`, `authenticated`, or `service_role`; it is invoked by its trigger.
- `public.prevent_submitted_digital_product_storage_mutation()` is SECURITY DEFINER with an empty search_path. It limits its logic to `takiya-product-files`, resolves the product ID from the first object-path segment, and blocks update/delete for digital-file products unless status is draft or rejected. For allowed mutations it removes the corresponding validation row. EXECUTE was not granted to `anon`, `authenticated`, or `service_role`; it is invoked by its trigger.
- `public.is_admin()` is SECURITY DEFINER with an empty search_path and checks the current `auth.uid()` against an active admin profile. EXECUTE is granted to `authenticated`, not `anon` or `service_role`. Its result is used by the seller-document and product-file read policies.

### Restore/release implications

- Preserve the two project-owned triggers and their function definitions separately from platform-managed Storage triggers.
- Recreate only reviewed project-owned definitions on a disposable clone; do not replay the platform-managed trigger set.
- Validate the exact nine policy expressions, role targets, permissive mode, and the effective OR behavior after restore.
- Required isolated tests still outstanding: owner vs other seller, active vs inactive seller, draft/pending_review/rejected/published status, admin vs ordinary authenticated user, anonymous direct Storage API access, signed URL expiry/revocation, and seller-application owner/admin isolation.
- This is a catalog review, not a security certification. No live access tests, uploads, deletes, policy changes, or trigger changes were performed.


## Live Edge Function source/version reconciliation — 2026-12-31

Both active functions were retrieved read-only from the Live project. No function was deployed, changed, invoked, or reconfigured.

| Function | Live state | Live version / bundle SHA-256 | Candidate source comparison |
|---|---|---|---|
| `download-digital-product` | ACTIVE; JWT verification enabled; import map disabled | v1; `0a801d91a51fc37fec00ffba054d5bb3c74efd430fafa333638c1eeb0e0097ff` | `index.ts` exactly matches the candidate branch; deployed `handler.ts` does **not** match candidate branch `handler.ts` (Live 182 lines / 9,833 chars; candidate 210 lines / 11,801 chars). |
| `process-account-deletion` | ACTIVE; JWT verification enabled; import map disabled | v1; `f2eb15ccfbe2aa404befb00d43b3fc3c202649bd24e98a4a34091b02a2fb81b1` | Deployed `index.ts` exactly matches the candidate branch (212 lines / 9,176 chars). |

### Critical download-handler drift

The deployed `download-digital-product/handler.ts` is missing candidate-branch protections:
- It does not check the explicit `DIGITAL_FILE_TRANSFER_ENABLED === "true"` release flag before processing a download request.
- It does not validate a fresh, clean malware-scan evidence row bound to the exact Storage object ID, update timestamp, byte size, and scan metadata before issuing access.
- The candidate branch adds a maximum scan-age check (24 hours) and rejects missing, stale, infected, errored, malformed, or mismatched scan evidence.

This is a release-blocking deployed-code drift, not a proof that a customer file was exposed. At the time of the inventory, `takiya-product-files` contained 0 objects and the Live transaction tables previously inventoried contained 0 orders/payments; no successful download path was demonstrated. However, the deployed Edge Function is ACTIVE and lacks the candidate's explicit server-side kill switch, so do not rely on the UI or the empty bucket as a durable safety control.

### Required remediation gate

- Preserve this exact deployed bundle identity and source comparison in the recovery evidence.
- Restore and test the candidate branch's handler in an isolated environment first, including feature-flag OFF/ON, valid/invalid/stale malware evidence, object-version changes, customer entitlement, refunds, and signed URL expiry.
- Independently review the exact candidate commit and environment configuration.
- Only after backup/restore and all release gates pass may a separately approved Production deployment be considered. No Production function deployment or secret/configuration change was performed in this review.


## Candidate download-handler test and CI audit — 2026-12-31

Read-only review of `supabase/functions/download-digital-product/index.test.ts` found 18 Deno test cases. The candidate suite covers:
- Canonical CORS origin and rejection of foreign origins.
- Method/content-type validation, bearer session requirement, malformed product IDs, and invalid/expired sessions.
- Feature flag missing, false, uppercase TRUE, or non-`true` values; all must return 423 before access grant or signed URL creation.
- Unpaid/cancelled/refunded/failed order states, missing entitlement, missing Storage object, and order ownership mismatch.
- Access-grant RPC failure, and ordering the grant before signed URL generation.
- Missing, infected, errored, stale, mismatched, malformed, and future-dated malware evidence, including object ID/update timestamp/byte size/hash/scanner metadata.
- Short-lived 60-second signed URL, no-store response, oversized request body, repeat purchases, path traversal/tampering, unsafe filenames, unsupported MIME, and oversized file metadata.

The quality workflow contains explicit `deno check` and `deno test --allow-env` steps for this function. However, GitHub returned no workflow runs and no combined status checks for current documentation HEAD `766754b3a7eb1385d8b33d29a7495ab25700e00b`. The local execution environment did not have Deno installed. Therefore these are **reviewed test cases, not executed or passing test evidence**. A successful Deno run on the exact current candidate HEAD remains required.
