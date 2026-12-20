# Digital product delivery security review — 2026-12-20

## Scope and evidence

Reviewed the current `main` frontend source (`app.js`, blob `653ba6c87559387fd81d508a24199c304b35fa76`) and `index.html` (blob `84103e61352559e4ca7b72ddb42893624d29cbdd`), plus the previously completed read-only staging review. The migration files could not be reliably resolved by the legacy filenames listed in the old `supabase/SETUP.md`; this review therefore does not claim a fresh line-by-line SQL audit of the main delivery RPC or Storage policies.

## Current frontend behavior

### Upload
- Browser accepts files from 1 byte through 50 MiB.
- Filename is normalized and a random object path is generated under `product_id/`.
- Upload uses bucket `takiya-product-files`, then upserts `product_files` metadata with original name, MIME type, byte size, and uploader ID.
- If metadata upsert fails, the just-uploaded object is removed.
- If replacing a previous file, old-object cleanup happens after the new metadata is written.
- Browser-side size checks and MIME values are user-controlled and are not security controls.

### Download
- Browser calls `get_entitled_product_file(p_product_id)`.
- It then creates a 60-second signed URL directly from the returned bucket and object path.
- The URL is opened in a new tab.
- The frontend does not itself impose a download count, entitlement expiry, refund/chargeback revocation, or product/seller suspension check; those must be enforced by the server-side entitlement RPC and storage configuration.

## Findings and required controls

| Priority | Finding | Required action |
|---|---|---|
| Critical | Main live database contract is not deployed to either existing live project. | Keep frontend disconnected until one canonical schema is reconciled and release-gated. |
| High | Frontend upload limit is only a browser check. | Enforce byte-size limit server-side/storage-side; validate MIME allow-list, extension, and file signature. |
| High | Download authorization depends on `get_entitled_product_file` and Storage ACLs, which were not freshly re-audited from the unresolved main migration path. | Inspect exact function definition and bucket/object policies in the canonical schema before release. |
| High | Frontend entitlement call is product-based; the UI does not supply an order/delivery identifier. | Ensure server resolves the authenticated customer's qualifying paid order(s) and rejects pending/unpaid, refunded, charged-back, revoked, or otherwise ineligible purchases. |
| High | No frontend-visible download counter or expiry policy. | Decide product policy; if limits/expiry are required, enforce atomically server-side and log attempts. |
| High | Refund/chargeback and seller/product suspension revocation are not visible in the frontend. | Define and enforce the entitlement revocation rule in the database/function, not in browser code. |
| Medium | Old object deletion follows metadata replacement. A failed cleanup can leave an orphaned private object. | Add a safe cleanup job/report; never delete the old object before the new metadata is committed. |
| Medium | The client trusts the returned bucket and object path when creating a signed URL. | Restrict RPC output to the one approved private bucket and a server-validated object path; never allow arbitrary bucket selection. |
| Medium | Any Edge Function CORS policy must be checked. Staging function previously used wildcard CORS. | Replace wildcard CORS with exact allowed production origins before use. |

## Comparison with staging implementation already inspected

The staging `digital-product-download` Edge Function is stronger than the main browser flow in several respects:
- requires POST and a bearer token;
- resolves the caller through Auth;
- binds the delivery row to the authenticated customer;
- checks expiry and download count;
- creates a short-lived signed URL from a private bucket;
- returns the URL only after a service-role-only finalizer succeeds;
- finalizer atomically increments download count and denies anon/authenticated direct execution.

However, staging is not a drop-in solution:
- staging uses bucket `digital-deliveries` and a different delivery model;
- runtime concurrency, expiry-boundary, replay, and cross-customer tests were not run;
- wildcard CORS needs restriction;
- bucket lacks a MIME allow-list;
- current entitlement design does not re-check current order/payment/refund state at download time.

Do not copy the staging function blindly into main. First reconcile a canonical delivery schema and policy.

## Required acceptance tests

Run only after a canonical schema and controlled test identities exist:
1. Anonymous request is denied.
2. Customer A cannot retrieve Customer B's file or delivery.
3. A customer with only pending/unpaid order is denied.
4. Paid eligible customer receives a short-lived URL for the correct object only.
5. Refund, chargeback, order cancellation, product unpublishing, or seller suspension follows the explicitly approved revocation policy.
6. Expired delivery and exhausted download limit are denied.
7. Concurrent requests cannot exceed the configured download limit.
8. Replayed requests do not bypass counters or authorization.
9. Invalid MIME, extension mismatch, oversized file, and invalid file signature are rejected server-side.
10. Storage bucket is private; anonymous direct object reads fail.
11. Signed URL expires as configured.
12. CORS rejects unapproved origins.

## Release decision

**BLOCKED.** The main frontend's upload/download flow must not be connected to a live project yet. The exact main SQL function and Storage policy definitions need a fresh audit against the selected canonical migration sequence. No live schema change, deployment, payment activation, or file transfer was performed as part of this review.
