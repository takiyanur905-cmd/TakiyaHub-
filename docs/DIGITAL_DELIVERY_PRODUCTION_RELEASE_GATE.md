# Digital Delivery Production Release Gate

Status: **BLOCKED — do not enable Digital File Transfer.**

## Required before launch
- [x] Product file bucket `takiya-product-files` is private with MIME and size allowlists.
- [x] Seller ownership and listing-approval checks are covered by disposable PostgreSQL tests.
- [x] Paid-order entitlement and item-level settled-refund revocation logic is covered in CI draft tests.
- [ ] Review and apply the seller/admin-only private Storage read-policy migration only after final release review. It restores seller read of the seller's own draft/rejected files and Admin review access, while revoking browser execution of the legacy one-argument buyer entitlement predicate. It deliberately does not grant buyers direct Storage `SELECT`; buyer downloads must use the entitlement-checked Edge Function. Preserve the existing seller-scoped INSERT/UPDATE/DELETE policies; do not make the bucket public.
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
- It first calls the service-role-only `record_digital_access_grant` RPC after rechecking the caller's paid order item. Only after that grant succeeds does it mint a 60-second signed URL. A failed grant does not mint any URL.
- The browser now calls `download-digital-product` and no longer calls the entitlement RPC or creates a Storage signed URL directly. The existing buyer transfer flag remains hard-disabled.
- Added Deno type-check and handler tests to Quality Checks, including no entitlement, missing object, cross-customer order, failed grant, successful grant ordering, and repeat purchase coverage.
- This is PR-only draft code. The Edge Function is not deployed, no new database RPC or Storage policy was applied, and no signed URL has been issued in Production.
- Exact-head CI evidence (2026-12-27, PR #141 head `1adc103fb27e504cb34ae275c8ea546550046ed6`): Quality Checks 9/9 jobs, PortPos Backend Checks 2/2 jobs, and Combined Refund/Delivery Runtime Gate 1/1 job all completed successfully. This includes the disposable full-schema PostgreSQL, browser smoke, PortPos backend, and refund/delivery runtime suites; it does not establish hosted Auth/Storage behavior or production readiness.
- Remaining gates: hosted Auth/Storage API tests; short-lived URL expiry and post-refund behavior; browser smoke against a disposable hosted-like environment; independent security review; backup/restore and rollback evidence.
- Signed URLs are bearer credentials until expiry. With the current 60-second TTL, a URL already issued may remain usable until it expires even if a later exception-review refund completes; this bounded revocation window must be explicitly accepted or replaced with a streaming proxy before buyer delivery can be released.


## Follow-up exact-head CI verification — 2026-12-27

- PR #141 documentation-integrated head: `a98cb52093fbc6e7561c943c65e2d656c067302b`.
- Quality Checks run [52087786403](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/52087786403): **9/9 jobs passed**, including full-schema PostgreSQL, seller NET payable, payout maker-checker, desktop/mobile browser smoke, static checks, migration gate, and independent refund/digital-delivery fail-closed checks.
- PortPos Backend Checks run [52087786347](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/52087786347): **2/2 jobs passed**, including disposable PostgreSQL atomic IPN/idempotency, rollback, ACL and concurrent duplicate-IPN checks, plus Edge Function checks.
- Combined Refund/Delivery Gate run [52087786527](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/52087786527): **1/1 job passed**, including item-level refund reservation concurrency, delivery access-grant/refund races, and assertions that refund completion remains hard-disabled and ungranted.
- These are exact-commit CI results on disposable environments. They do not close hosted Auth/Storage API, provider onboarding/sandbox, backup/restore, rollback, independent security review, or legal/operational gates.
- No Live Supabase change, merge, deployment, feature activation, or payment collection occurred.


## Private Storage read boundary and post-grant URL minting — 2026-12-27

- Added forward migration `20261227120000_restore_private_product_file_read_policy.sql` after disposable Storage API evidence showed the SELECT policy was missing. The policy grants direct reads only to the owning seller and Admin; the legacy one-argument buyer predicate is no longer executable by browser roles.
- Buyer direct Storage reads remain denied. The buyer path is the `download-digital-product` Edge Function, which validates caller-scoped entitlement, verifies the paid order item, records `record_digital_access_grant`, and only then creates a 60-second signed URL.
- Improved the handler so a failed access-grant RPC results in **zero signed URLs minted**. Deno regression asserts grant-before-sign ordering and no URL creation on grant failure.
- Exact-head CI on `355c096ec7e88426f70bcf01398b74ac26972e15`: Quality Checks #3490, PortPos Backend Checks #239, and Combined Refund/Delivery #1213 passed on disposable CI environments. The Storage API integration job exercised owner upload/list/read/replace/delete and denied other seller, buyer, anonymous, cross-owner upload, and disallowed MIME cases.
- This does not close hosted Auth/Storage tests, signed URL expiry/post-refund behavior, independent security review, or backup/restore and rollback evidence. No Live policy, function, flag, or deployment was changed.
