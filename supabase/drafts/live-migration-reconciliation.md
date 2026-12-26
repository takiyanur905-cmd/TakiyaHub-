# Live migration reconciliation — read-only snapshot

Date checked: 2026-12-25
Canonical Supabase project: TakiyaHub, ref `sgtxegownblxckdxlmbs`
Repository: `takiyanur905-cmd/TakiyaHub-`

## Current read-only findings

- Supabase reports the canonical project as active and healthy.
- Live migration history contains **38** entries.
- The repository `supabase/migrations/` directory on `main` contains **39** migration files.
- Live migration names correspond to repository migration names, but exact version alignment is not complete:
  - Live `20261225141201_product_file_content_validation`; repository file is `20261225160000_product_file_content_validation.sql`.
  - Live `20261225141206_portpos_payment_attempts`; repository file is `20261225160001_portpos_payment_attempts.sql`.
  - Repository migration `20261225170000_atomic_portpos_ipn_finalization.sql` has **no matching Live migration-history entry**.
- The Live `public.portpos_payment_attempts` table exists, but read-only catalog inspection returned no public function whose name contains `portpos`; in particular, `record_verified_portpos_payment` is absent.
- The only deployed Edge Function is `process-account-deletion`. `validate-product-file` and `portpos-payment` are not deployed.
- The `takiya-product-files` bucket is private, has a 50 MiB limit, and currently allows **14** MIME types. The current 9-type allowlist is not applied to Live.
- The combined read-only inventory query returned no rows for `public.product_files` or objects in `takiya-product-files` at the time checked.
- Frontend flags remain fail-closed: `digitalFileUploadEnabled: false` and `portposCheckoutEnabled: false`.

## Current source change under review

PR #138 remains Draft/open and unmerged. It preserves the already-applied `20261221230544_product_storage_mime_allowlist.sql` unchanged and adds a new CLI-generated forward migration:

`20261225170718_tighten_product_file_mime_allowlist.sql`

That migration:
- preserves bucket privacy and the 50 MiB limit;
- preflights existing product-file metadata and Storage object MIME metadata, and aborts rather than deleting or silently stranding unsupported files;
- narrows the bucket and validated metadata constraint to the same 9 MIME types used by the server-side validator;
- is applied only in disposable PostgreSQL CI for testing, not to Live.

Exact-head Quality Checks and the Combined Refund/Delivery runtime test passed on 2026-12-25. These are disposable database and mocked browser checks, not hosted Auth/Storage verification.


## Additional exact catalog comparison (read-only)

A second catalog pass compared the Live effects with the two repository migration files:

- **Product validation migration effects are present and structurally aligned.** Live has all 8 expected columns in `product_file_content_validations`, the 1–50 MiB and lowercase SHA-256 checks, the product-file foreign key, RLS enabled, and no anon/authenticated table access. The service-role-only evidence RPC has the expected seven-argument signature, `SECURITY DEFINER`, empty `search_path`, and service-role-only execute grant.
- The Live `products_require_content_validation` trigger and `submitted_digital_product_storage_immutable` trigger are enabled. The Live seller-update and private Storage insert/update/delete policies enforce the draft/rejected seller scope expected by the migration. The evidence table currently contains **0 rows**.
- **PortPos attempts migration effects are present and structurally aligned.** Live has all 13 expected columns, all 9 checks/keys/foreign-key constraints, and the three expected supporting indexes (including the one-active-attempt-per-order unique partial index). Its table has RLS enabled, no anon/authenticated SELECT, and service-role table access. The attempts table currently contains **0 rows**.
- The existing Live `record_verified_order_payment(uuid,text,text,bigint,bigint,text)` RPC is `SECURITY DEFINER`, has an empty `search_path`, and is executable by `service_role` only. However, the atomic wrapper `record_verified_portpos_payment(uuid,text,text,bigint)` is still absent, and the atomic migration remains absent from migration history.

This confirms the **resulting schema effects** for the two timestamp-mismatched migrations, but it does not recover the exact original SQL text or prove which deployment command produced the history versions. Preserve that provenance gap; do not repair migration history just because the catalog appears aligned.


## Atomic PortPos wrapper compatibility review (read-only)

The Live `record_verified_order_payment(uuid,text,text,bigint,bigint,text)` function was read in full and compared with the source atomic wrapper migration:

- The Live ledger RPC requires the `service_role` JWT, locks the order row, requires `pending_payment` (or returns the exact same verified payment on an idempotent retry), checks the captured amount against the order total, and requires BDT.
- It enforces the current zero-commission rule by requiring the Seller NET argument to equal the full captured amount. The source wrapper passes `p_amount_minor` for both captured amount and Seller NET, matching that rule.
- It writes a verified `payment_records` row using provider `portpos` and the invoice ID as provider reference. The source wrapper's already-verified retry lookup uses the same provider/reference/amount/currency/status fields.
- The Live payment-record unique key is `(provider, provider_reference)`; its amount and currency checks match the wrapper assumptions.

**Conclusion:** the source atomic wrapper is compatible with the currently observed Live ledger RPC and payment-record schema at the SQL-contract level. This is not a runtime payment test and does not authorize applying the migration. PortPos credentials, merchant approval, provider IPN authentication, and the Edge Function remain unverified/not deployed.

The two timestamp-mismatched migration effects match the catalog, and their original SQL provenance has since been recovered from retained PostgreSQL logs and the migration-history rows, as documented below.


## Recovered migration SQL provenance and source comparison

The retained Live PostgreSQL logs and `supabase_migrations.schema_migrations` rows now provide direct evidence for both timestamp-mismatched migrations:

- At **2026-12-25 14:12:01.416 UTC**, the Live PostgreSQL log records the complete Product File Validation SQL submitted through the Supabase management API (`mgmt-api`, database role `postgres`). The corresponding history row is version `20261225141201`, name `product_file_content_validation`, with one stored SQL statement.
- At **2026-12-25 14:12:06.899 UTC**, the log records the complete PortPos Attempts SQL through the same management API. The corresponding history row is version `20261225141206`, name `portpos_payment_attempts`, with one stored SQL statement.
- The stored SQL bodies were retrieved read-only and compared with the current repository migration files after excluding line comments and formatting:
  - **PortPos Attempts:** exact non-comment SQL match.
  - **Product File Validation:** exact non-comment SQL match after two behavior-preserving source-format differences are normalized: the publication guard's nested `IF ... THEN IF NOT EXISTS` is flattened to a combined `AND NOT EXISTS`, and the trigger function's dollar-quote tag changes from `$fn# Live migration reconciliation — read-only snapshot

Date checked: 2026-12-25
Canonical Supabase project: TakiyaHub, ref `sgtxegownblxckdxlmbs`
Repository: `takiyanur905-cmd/TakiyaHub-`

## Current read-only findings

- Supabase reports the canonical project as active and healthy.
- Live migration history contains **38** entries.
- The repository `supabase/migrations/` directory on `main` contains **39** migration files.
- Live migration names correspond to repository migration names, but exact version alignment is not complete:
  - Live `20261225141201_product_file_content_validation`; repository file is `20261225160000_product_file_content_validation.sql`.
  - Live `20261225141206_portpos_payment_attempts`; repository file is `20261225160001_portpos_payment_attempts.sql`.
  - Repository migration `20261225170000_atomic_portpos_ipn_finalization.sql` has **no matching Live migration-history entry**.
- The Live `public.portpos_payment_attempts` table exists, but read-only catalog inspection returned no public function whose name contains `portpos`; in particular, `record_verified_portpos_payment` is absent.
- The only deployed Edge Function is `process-account-deletion`. `validate-product-file` and `portpos-payment` are not deployed.
- The `takiya-product-files` bucket is private, has a 50 MiB limit, and currently allows **14** MIME types. The current 9-type allowlist is not applied to Live.
- The combined read-only inventory query returned no rows for `public.product_files` or objects in `takiya-product-files` at the time checked.
- Frontend flags remain fail-closed: `digitalFileUploadEnabled: false` and `portposCheckoutEnabled: false`.

## Current source change under review

PR #138 remains Draft/open and unmerged. It preserves the already-applied `20261221230544_product_storage_mime_allowlist.sql` unchanged and adds a new CLI-generated forward migration:

`20261225170718_tighten_product_file_mime_allowlist.sql`

That migration:
- preserves bucket privacy and the 50 MiB limit;
- preflights existing product-file metadata and Storage object MIME metadata, and aborts rather than deleting or silently stranding unsupported files;
- narrows the bucket and validated metadata constraint to the same 9 MIME types used by the server-side validator;
- is applied only in disposable PostgreSQL CI for testing, not to Live.

Exact-head Quality Checks and the Combined Refund/Delivery runtime test passed on 2026-12-25. These are disposable database and mocked browser checks, not hosted Auth/Storage verification.


## Additional exact catalog comparison (read-only)

A second catalog pass compared the Live effects with the two repository migration files:

- **Product validation migration effects are present and structurally aligned.** Live has all 8 expected columns in `product_file_content_validations`, the 1–50 MiB and lowercase SHA-256 checks, the product-file foreign key, RLS enabled, and no anon/authenticated table access. The service-role-only evidence RPC has the expected seven-argument signature, `SECURITY DEFINER`, empty `search_path`, and service-role-only execute grant.
- The Live `products_require_content_validation` trigger and `submitted_digital_product_storage_immutable` trigger are enabled. The Live seller-update and private Storage insert/update/delete policies enforce the draft/rejected seller scope expected by the migration. The evidence table currently contains **0 rows**.
- **PortPos attempts migration effects are present and structurally aligned.** Live has all 13 expected columns, all 9 checks/keys/foreign-key constraints, and the three expected supporting indexes (including the one-active-attempt-per-order unique partial index). Its table has RLS enabled, no anon/authenticated SELECT, and service-role table access. The attempts table currently contains **0 rows**.
- The existing Live `record_verified_order_payment(uuid,text,text,bigint,bigint,text)` RPC is `SECURITY DEFINER`, has an empty `search_path`, and is executable by `service_role` only. However, the atomic wrapper `record_verified_portpos_payment(uuid,text,text,bigint)` is still absent, and the atomic migration remains absent from migration history.

This confirms the **resulting schema effects** for the two timestamp-mismatched migrations, but it does not recover the exact original SQL text or prove which deployment command produced the history versions. Preserve that provenance gap; do not repair migration history just because the catalog appears aligned.


## Atomic PortPos wrapper compatibility review (read-only)

The Live `record_verified_order_payment(uuid,text,text,bigint,bigint,text)` function was read in full and compared with the source atomic wrapper migration:

- The Live ledger RPC requires the `service_role` JWT, locks the order row, requires `pending_payment` (or returns the exact same verified payment on an idempotent retry), checks the captured amount against the order total, and requires BDT.
- It enforces the current zero-commission rule by requiring the Seller NET argument to equal the full captured amount. The source wrapper passes `p_amount_minor` for both captured amount and Seller NET, matching that rule.
- It writes a verified `payment_records` row using provider `portpos` and the invoice ID as provider reference. The source wrapper's already-verified retry lookup uses the same provider/reference/amount/currency/status fields.
- The Live payment-record unique key is `(provider, provider_reference)`; its amount and currency checks match the wrapper assumptions.

**Conclusion:** the source atomic wrapper is compatible with the currently observed Live ledger RPC and payment-record schema at the SQL-contract level. This is not a runtime payment test and does not authorize applying the migration. PortPos credentials, merchant approval, provider IPN authentication, and the Edge Function remain unverified/not deployed.

The two timestamp-mismatched migration effects also match the catalog, but their original SQL provenance remains unknown. A safe next step is to obtain the original migration execution/export logs from the operator or deployment environment; do not infer the exact applied SQL from matching catalog objects alone.

 to `$`. The resulting SQL bodies match byte-for-byte after those rewrites.
- The history versions match the UTC second in the execution logs. The two migrations were therefore applied via the management API SQL path and recorded by the API's migration-history insertion, rather than by the repository filename timestamps.

**Provenance conclusion:** the timestamp mismatch is explained, and the stored SQL is reconciled with the repository source at the SQL-body level. No migration-history repair is needed for these two entries. Keep the raw log and stored history evidence as the audit trail.

The atomic PortPos wrapper migration remains absent from Live history and its RPC remains absent from the catalog. It has not been applied.


## Backup and restore readiness (plan-aware)

The TakiyaHub project is currently on the **Supabase Free plan**. Supabase's current documentation says Free projects do not receive automatic daily database backups; a manual logical export using the Supabase CLI is the supported route. Pro and higher plans receive daily backups. Sources:
- [Supabase Free Plan backups FAQ](https://supabase.com/kb/faqs/platform/free-plan-backups)
- [Supabase Database Backups guide](https://supabase.com/docs/guides/platform/backups)

Important restore scope:
- A default `supabase db dump` is not a complete project backup: the CLI excludes Supabase-managed schemas such as `auth` and `storage`, and the default dump contains neither data nor custom roles.
- Supabase database backups do not include the actual Storage API objects; only database metadata is included. Storage object bytes need a separate export/backup and separate restore verification.
- The current read-only inventory found no `product_files` rows or objects in `takiya-product-files`, but this does not prove that other Storage buckets or Auth records are empty.

Official CLI reference: [supabase db dump](https://supabase.com/docs/reference/cli/supabase-status). The manual restore guide is [Backup and Restore using the CLI](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore).

**Backup gate status: NOT COMPLETE.** No backup file has been generated, no restore has been tested, and no paid plan/add-on has been enabled. The current connector provides read-only SQL and project inspection but no backup-download/restore-artifact action. A safe next step requires an owner-run manual export using the Supabase CLI and the database connection credentials, followed by restore into an isolated local PostgreSQL/Supabase environment. Keep the credentials private; do not paste passwords or service-role keys into chat. Include separate Storage object export if any objects exist.

## Reconciliation blocker and safe next steps

Do **not** run `supabase db push`, `supabase migration repair`, or apply the new MIME migration to Live yet.

Before any Live migration:
1. Recover the exact SQL/deployment provenance for the two timestamp-mismatched Live entries and compare their effects to the repository files.
2. Determine why the atomic PortPos migration is absent from Live history and verify the intended schema/RPC state before any PortPos function deployment.
3. Compare the complete Live catalog (tables, constraints, triggers, indexes, functions, grants, RLS and Storage policies) against the reviewed migration chain.
4. Establish an approved backup and verify restore in isolation.
5. Prepare a versioned migration plan with exact checksums, rollback/compensation steps, and a separate owner approval.

No Live DDL, migration-history repair, Auth-user creation, email, Storage object mutation, Edge Function deployment, secret change, frontend deployment, payment, refund, payout, or money movement was performed during this inspection. Keep upload, checkout, digital delivery, refund completion and payout execution disabled until their independent Release Gates and approvals are complete.


## Exact Live recheck — 2026-12-27 (read-only)

A fresh read-only inspection was performed against the canonical project after the PR #141 integration CI completed. No database or project settings were changed.

- **Migration history:** 38 entries are present. The latest entries remain `20261225141201_product_file_content_validation` and `20261225141206_portpos_payment_attempts`. The atomic PortPos IPN finalization migration is still not recorded in Live.
- **Edge Functions:** only `process-account-deletion` is deployed and ACTIVE. Neither `validate-product-file` nor `portpos-payment` is deployed.
- **Private product bucket:** `takiya-product-files` remains private, has a 50 MiB limit, and allows 14 MIME types. The reviewed validator and forward migration target 9 types. Do not narrow the live bucket until the separate migration preflight and backup gate are approved.
- **Product files:** `public.product_files` has 0 rows and `storage.objects` has 0 objects in `takiya-product-files` at the time of this recheck.
- **Storage access policies:** the live product bucket has authenticated INSERT, UPDATE and DELETE policies (`takiyah_private_insert/update/delete`) but no SELECT policy for buyer entitlement. The only SELECT policy on `storage.objects` is for seller application documents, not product downloads.
- **PortPos atomic RPC:** no public function with a PortPos name exists; `record_verified_portpos_payment` remains absent.
- **Frontend configuration:** the repository's public `config.js` still sets `digitalFileUploadEnabled: false` and `portposCheckoutEnabled: false`. These are deliberate fail-closed settings, not a defect to bypass.
- **Security Advisor:** the latest warning-level read still reports leaked-password protection disabled and 17 authenticated-callable SECURITY DEFINER functions. These warnings must be interpreted with the existing function-by-function review; do not blanket-revoke application RPCs.

### Updated release gate decision

The disposable PostgreSQL and CI evidence is now green on PR #141 head `8ef4a56b423eba1755766663965ff44cada5a0f6` (Quality Checks #3330, PortPos Backend Checks #64, Combined Refund/Delivery Gate #1144). This does **not** close hosted Auth/Storage, payment-provider, backup/restore, or external browser gates.

The next safe operational dependency is a verified off-site backup and isolated restore rehearsal, followed by a versioned Live migration plan with checksums and compensating steps. The Supabase connector used here exposes read-only project inspection and SQL for this task; it does not provide a backup artifact/restore workflow. No database password, service-role key, or payment secret should be pasted into chat. No paid plan or add-on is authorized.

No Live DDL, migration-history repair, Storage policy, bucket setting, Edge Function, secret, Auth setting, or frontend flag was changed during this recheck. Keep upload, checkout, buyer download, refund completion and payout execution disabled.
