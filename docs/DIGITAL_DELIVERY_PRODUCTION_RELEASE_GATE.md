# Digital Delivery Production Release Gate

Status: **BLOCKED — do not enable Digital File Transfer.**

## Required before launch
- [x] Product file bucket `takiya-product-files` is private with MIME and size allowlists.
- [x] Seller ownership and listing-approval checks are covered by disposable PostgreSQL tests.
- [x] Paid-order entitlement and item-level settled-refund revocation logic is covered in CI draft tests.
- [ ] Apply the reviewed refund-aware Storage policy migration only after final release review. Production currently has no `storage.objects` policies for `takiya-product-files`; do not make the bucket public.
- [ ] Run real hosted Storage API tests for seller upload/update/delete, paid buyer download, unentitled buyer denial, refunded-item denial, and non-refunded item retention.
- [ ] Verify signed URL expiry, path tampering, MIME spoofing, oversized upload, and cross-seller isolation against the hosted Storage API.
- [ ] Confirm digital entitlement and refund revocation remain synchronized under concurrent requests.
- [ ] Re-run the independent Digital Delivery Release Gate after the Storage policy is applied and hosted tests pass.

## Current safe state
- `DIGITAL_FILE_TRANSFER_ENABLED=false`
- `takiya-product-files` remains private.
- No buyer download policy is currently enabled in Production.
- No file is made public and no delivery entitlement is granted by this release.

A passing database-only RLS test is not proof of hosted Storage API behavior. Keep this gate blocked until the hosted tests are evidenced.
