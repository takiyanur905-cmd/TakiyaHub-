# Digital Delivery Production Release Gate

Status: **BLOCKED — do not enable Digital File Transfer.**

## Required before launch
- [x] Product file bucket `takiya-product-files` is private with MIME and size allowlists.
- [x] Seller ownership and listing-approval checks are covered by disposable PostgreSQL tests.
- [x] Paid-order entitlement and item-level settled-refund revocation logic is covered in CI draft tests.
- [ ] Reconcile and apply the reviewed refund-aware Storage policy migration only after final release review. Read-only Production inspection on 2026-12-27 found three existing `storage.objects` policies for `takiya-product-files`: `takiyah_private_insert`, `takiyah_private_update`, and `takiyah_private_delete`. They scope seller writes to the active owning seller and editable draft/rejected product records. No buyer `SELECT` policy is present. Preserve/review these existing policies rather than assuming the bucket has no policies; do not make the bucket public.
- [ ] Run real hosted Storage API tests for seller upload/update/delete, paid buyer download, unentitled buyer denial, refunded-item denial, and non-refunded item retention.
- [ ] Verify signed URL expiry, path tampering, MIME spoofing, oversized upload, and cross-seller isolation against the hosted Storage API.
- [ ] Confirm digital entitlement and refund revocation remain synchronized under concurrent requests.
- [ ] Re-run the independent Digital Delivery Release Gate after the Storage policy is applied and hosted tests pass.

## Current safe state
- `DIGITAL_FILE_TRANSFER_ENABLED=false`
- `takiya-product-files` remains private; the read-only inventory found 0 objects and 0 `public.product_files` rows.
- Existing seller-scoped INSERT/UPDATE/DELETE policies remain in place; their presence does not enable the frontend upload flow.
- The frontend upload flag remains disabled, and no buyer download `SELECT` policy is enabled in Production.
- No file is made public and no delivery entitlement is granted by this release.

A passing database-only RLS test is not proof of hosted Storage API behavior. Keep this gate blocked until the hosted tests are evidenced.

## Buyer download Edge Function draft — 2026-12-27

- Added `supabase/functions/download-digital-product/` as a server-controlled buyer download path.
- The handler validates the configured `FRONTEND_URL` origin, customer JWT, product UUID, caller-scoped `get_entitled_product_file` result, private bucket/path, Storage object presence, and ownership of a paid order item.
- It creates a 60-second signed URL server-side, then calls the service-role-only `record_digital_access_grant` RPC. The URL is returned only after the grant RPC succeeds; otherwise it is discarded.
- The browser now calls `download-digital-product` and no longer calls the entitlement RPC or creates a Storage signed URL directly. The existing buyer transfer flag remains hard-disabled.
- Added Deno type-check and handler tests to Quality Checks, including no entitlement, missing object, cross-customer order, failed grant, successful grant ordering, and repeat purchase coverage.
- This is PR-only draft code. The Edge Function is not deployed, no new database RPC or Storage policy was applied, and no signed URL has been issued in Production.
- Exact-head CI evidence (2026-12-27, PR #141 head `1adc103fb27e504cb34ae275c8ea546550046ed6`): Quality Checks 9/9 jobs, PortPos Backend Checks 2/2 jobs, and Combined Refund/Delivery Runtime Gate 1/1 job all completed successfully. This includes the disposable full-schema PostgreSQL, browser smoke, PortPos backend, and refund/delivery runtime suites; it does not establish hosted Auth/Storage behavior or production readiness.
- Remaining gates: hosted Auth/Storage API tests; short-lived URL expiry and post-refund behavior; browser smoke against a disposable hosted-like environment; independent security review; backup/restore and rollback evidence.
- Signed URLs are bearer credentials until expiry. With the current 60-second TTL, a URL already issued may remain usable until it expires even if a later exception-review refund completes; this bounded revocation window must be explicitly accepted or replaced with a streaming proxy before buyer delivery can be released.
