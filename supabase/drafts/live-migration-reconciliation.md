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

## Reconciliation blocker and safe next steps

Do **not** run `supabase db push`, `supabase migration repair`, or apply the new MIME migration to Live yet.

Before any Live migration:
1. Recover the exact SQL/deployment provenance for the two timestamp-mismatched Live entries and compare their effects to the repository files.
2. Determine why the atomic PortPos migration is absent from Live history and verify the intended schema/RPC state before any PortPos function deployment.
3. Compare the complete Live catalog (tables, constraints, triggers, indexes, functions, grants, RLS and Storage policies) against the reviewed migration chain.
4. Establish an approved backup and verify restore in isolation.
5. Prepare a versioned migration plan with exact checksums, rollback/compensation steps, and a separate owner approval.

No Live DDL, migration-history repair, Auth-user creation, email, Storage object mutation, Edge Function deployment, secret change, frontend deployment, payment, refund, payout, or money movement was performed during this inspection. Keep upload, checkout, digital delivery, refund completion and payout execution disabled until their independent Release Gates and approvals are complete.
