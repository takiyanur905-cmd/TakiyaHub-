# Product Storage pre-change snapshot — 2026-12-21

Project: `botosranvfrifjfudbtc`.

- Bucket: `takiya-product-files`
- Public: `false`
- File size limit: `52428800` bytes (50 MiB)
- Allowed MIME types: `NULL` (unrestricted by bucket metadata)
- Product-file rows: 0
- Storage objects in bucket: 0
- Existing product-file MIME values outside the proposed allowlist: 0

The reversible compensation SQL is `supabase/ops/rollback/product_storage_mime_allowlist.sql`. It restores the bucket to private, 50 MiB, and NULL MIME metadata, and drops the added table constraint. This is a targeted metadata snapshot, not a full project backup.

The allowlist does not validate file content signatures. Product upload/download remains disabled in the app until server-side signature checks and real private Storage tests are complete.
