# Digital Storage Isolation and Runtime Test Matrix

Date: 2026-12-20  
Scope: source-level review and proposed tests only. No database, Storage, payment, or production changes were made.

## 1. Current CI coverage and limits

The GitHub Actions workflow `.github/workflows/quality.yml` currently runs:
- JavaScript syntax checks for `app.js`, `config.js`, and `scripts/check.js`.
- Frontend DOM-reference checks.
- Reviewed migration inventory validation.
- SQL dollar-quote delimiter checks.

These are useful static checks. They do **not** start PostgreSQL/Supabase, apply migrations, parse SQL semantics, evaluate RLS policies against JWT identities, create Storage objects, or exercise real browser flows. A green CI run therefore does not prove database migrations or access-control behavior at runtime.

## 2. Source-level observations

- The product file bucket is private and configured for a 50 MiB maximum.
- Storage upload/update/delete policies require the authenticated user to own an eligible digital-file listing and have an active seller profile.
- Storage read policy permits the listing's seller based on `products.seller_id = auth.uid()`, without also checking that the seller profile remains active. This preserves seller access to their own stored object after seller deactivation. Decide explicitly whether that is intended; if not, add an active-seller condition and test it before migration.
- Buyer Storage reads are limited by an order in `paid`, `processing`, or `completed` state.
- The entitlement RPC applies the same order-state condition before returning file metadata. The frontend then creates a 60-second signed URL.
- The listing approval RPC checks for a `product_files` row, but does not independently compare client-supplied `original_name`, `mime_type`, and `byte_size` against authoritative Storage object metadata.
- The browser upload code passes the browser-provided MIME type and file name. Browser checks are convenience checks, not a security boundary.

## 3. Runtime test matrix (must be run on an isolated disposable staging project)

Use two independent seller accounts, two customer accounts, and one admin account created specifically for testing. Do not use production accounts or production data. Test files should be harmless, non-executable fixtures with known hashes and sizes.

| Test | Identity / setup | Expected result |
|---|---|---|
| Upload ownership | Seller A uploads to Seller A's eligible draft listing | Allowed |
| Cross-seller upload | Seller A uploads into Seller B's product UUID folder | Denied |
| Inactive seller upload | Deactivate Seller A, then upload | Denied |
| Listing-state upload | Attempt upload to published/approved listing | Denied |
| Cross-seller object read | Seller B reads Seller A's object | Denied |
| Inactive seller object read | Deactivate Seller A and read own existing object | Confirm intended policy; current source allows it |
| Anonymous object read | No JWT reads private object | Denied |
| Unpaid buyer read | Customer A has pending-payment order | Denied |
| Paid buyer read | Customer A has verified paid order | Allowed |
| Other buyer read | Customer B attempts Customer A's object | Denied |
| Refunded/cancelled buyer read | Order state changed away from paid/processing/completed | Denied on a fresh Storage authorization check |
| Metadata spoofing | Submit false MIME type, byte size, or original name | Must be rejected or corrected by trusted server-side validation; current source does not prove this |
| Oversize object | Upload greater than 50 MiB | Denied by Storage |
| MIME spoofing | Harmless file with misleading extension/content type | Must not become downloadable/published until server-side file-type validation exists |
| Re-upload cleanup | Replace a listing's file, force old-object deletion failure | New file status is clear; orphan is detectable and recoverable |
| Signed URL expiry | Generate a signed URL and use it after its 60-second expiry | Denied |
| Entitlement change after URL issue | Revoke entitlement after issuing URL, then use URL before expiry | Document the short remaining exposure window; signed URL may remain usable until expiry |

## 4. Required implementation decisions before production

1. Define allowed file types and maximum per-type sizes. Do not silently choose formats on the owner's behalf.
2. Add trusted server-side validation of actual object metadata and file content; never rely only on browser `file.type` or file name.
3. Decide whether malware scanning/quarantine is required before listing approval and buyer delivery.
4. Decide whether inactive sellers retain read access to their own uploads.
5. Define refund/revocation behavior for already-issued signed URLs and orphaned Storage objects.
6. Add automated database/runtime tests for cross-user RLS, Storage isolation, upload metadata integrity, and entitlement transitions.
7. Run real browser smoke tests only after the canonical schema is approved and safely deployed to an isolated staging environment.

## 5. Release status

This document is a test plan and source audit, not evidence that the tests have passed. The current CI workflow is static-only. No migrations were applied, no Supabase project configuration was connected to the frontend, and no payments or transfers were enabled.
