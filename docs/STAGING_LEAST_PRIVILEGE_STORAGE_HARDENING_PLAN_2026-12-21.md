# Staging least-privilege and Storage hardening plan — 2026-12-21

## Status and safety boundary

This is a preparation document only. No live grants, policies, bucket configuration, or database rows were changed. The read-only inventory query is at `supabase/ops/staging_privilege_policy_inventory_read_only.sql`.

Target under investigation: `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`). Do not run this against another project without rechecking the project identity. Do not apply a grant migration until the table-by-table matrix and application call-sites have been reconciled.

## Why a blanket revoke is not an acceptable migration

RLS and SQL privileges are separate gates:
- SQL grants decide whether a role can reach a table operation through the Data API.
- RLS decides which rows that role may see or mutate after access is granted.
- A table with RLS enabled can still be inaccessible if the required table privilege is revoked.
- A broad grant does not by itself prove data exposure when RLS is enabled, but it expands the blast radius if a permissive policy is later introduced.

Therefore, do not use a blanket `REVOKE ALL ON ALL TABLES IN SCHEMA public` as a one-step fix. It can silently break legitimate customer, seller, and admin screens and RPCs. First inventory each table's privileges, RLS status, policies, and real frontend/RPC dependencies.

## Required inventory and review sequence

1. Run the read-only SQL inventory against the explicitly confirmed Staging project.
2. Export the result and classify every table by intended client access:
   - public catalog read (only if intentionally public);
   - authenticated customer-owned read/write;
   - authenticated seller-owned read/write;
   - admin-only read/write through role-checked RPC;
   - internal finance/audit/ledger tables (no direct client writes; prefer narrowly scoped RPCs);
   - service-role-only backend tables.
3. Cross-check each classification against the actual frontend call-sites and every SECURITY DEFINER function. Do not infer table access from table names.
4. For each role/table pair, define the minimum required SQL privileges. Keep RLS predicates and WITH CHECK clauses as the row-level boundary.
5. Generate a forward-only migration with explicit per-table grants/revokes. Include a rollback plan and verify function execution grants separately.
6. Test anon, customer A, customer B, seller A, seller B, inactive user, finance admin A/B, super admin, and service_role against both allowed and denied paths.
7. Re-run the inventory and compare before/after. Verify the frontend still loads intended public and authenticated surfaces.

## Storage: current findings and safe next steps

The inspected `digital-deliveries` bucket is private, has a 100 MiB maximum, and has no MIME allowlist. Existing seller upload and own-object read policies do not provide a customer direct-read path; the intended delivery model is a short-lived signed URL after entitlement validation.

Do not enable customer direct bucket reads. Keep downloads behind the authenticated entitlement function and short-lived signed URLs.

A MIME allowlist must not be guessed. The accepted product formats are not yet owner-confirmed. Before setting `allowed_mime_types`, define supported file classes and extensions (for example, document, ebook, archive, audio, video, image) and test both extension and declared MIME mismatch cases. MIME metadata is client-controlled and is not content validation. For high-risk formats, validate signatures/magic bytes in a trusted upload-processing path before publication.

The 100 MiB cap is a current observed setting, not an approved product requirement. Revisit it only after deciding maximum product file size and expected bandwidth/cost.

## Required disposable tests before a live migration

### SQL grants and RLS
- anon cannot read or mutate finance, customer, seller, payout, refund, or private delivery rows;
- customer A cannot read customer B's orders/payments/refunds;
- seller A cannot read or mutate seller B's listings, delivery objects, or payout records;
- customer/seller cannot write ledger or audit rows directly;
- finance admin can perform only the approved admin RPCs;
- inactive and wrong-role accounts fail closed;
- authenticated RPC execute grants remain explicit, and no SECURITY DEFINER function is executable by PUBLIC/anon unless a documented public endpoint requires it.

### Storage
- approved active seller can upload only into the seller/product-scoped prefix;
- unapproved or inactive seller cannot upload, replace, or delete;
- seller cannot overwrite another seller's object;
- listing approval fails if the referenced object does not exist;
- customer without a verified paid entitlement cannot obtain a signed URL;
- entitled customer receives only the specific product object and the URL expires;
- MIME mismatch, oversized file, path traversal, duplicate object, and expired URL cases fail closed.

## Release restrictions

- Keep `DIGITAL_FILE_TRANSFER_ENABLED=false` and `PAYOUT_SETTLEMENT_ENABLED=false`.
- No real payment, refund, or payout test transactions.
- No live grant, RLS, bucket, MIME, or Storage policy changes from this preparation.
- A release migration requires a verified table matrix, disposable PostgreSQL/Supabase role tests, read-back verification, and explicit approval of the canonical target project.
