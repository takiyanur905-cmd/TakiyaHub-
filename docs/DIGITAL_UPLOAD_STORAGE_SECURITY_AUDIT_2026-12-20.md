# Digital Product Upload and Storage Security Audit — 2026-12-20

## Scope and method
Read-only source review of the main-branch marketplace migrations and browser upload/download code. No database changes, live uploads, penetration tests, or runtime tests were performed.

Files reviewed:
- `supabase/migrations/20261220000100_core_marketplace.sql`
- `supabase/migrations/20261220000200_security_hardening.sql`
- `supabase/migrations/20261220000300_orders_delivery_ledger.sql`
- `supabase/migrations/20261220000700_storage_object_approval_guard.sql`
- `app.js`
- `supabase/ops/drafts/order_write_privilege_hardening.sql`

## Positive controls found
1. The product file bucket is configured private, with a 50 MiB limit in the migration.
2. Storage object names are expected beneath a product-ID folder.
3. Upload policies scope objects to the authenticated seller who owns an eligible digital-file listing, and require an active seller profile.
4. Product-file metadata has owner/admin read access and seller insert/update policies.
5. Listing approval in migration 007 joins metadata to a real object in the expected private bucket and checks uploader ownership and product-folder prefix.
6. Entitlement RPC checks that the authenticated customer owns a paid/processing/completed order containing the product before returning file metadata.
7. Browser code creates a short-lived (60-second) signed URL only after the entitlement RPC succeeds.
8. Product/order/ledger direct writes are restricted; trusted RPCs own sensitive transitions.

These are source-level controls only; their deployed behavior has not been tested.

## Findings and required work

### D1 — Upload MIME/content type is unrestricted (medium; release blocker for public seller uploads)
The browser accepts any file up to 50 MiB and passes the browser-supplied `file.type` (or `application/octet-stream`) as Storage contentType. The bucket definition sets size and privacy but no MIME allow-list. The database metadata accepts any non-empty MIME string. Browser-provided MIME values are untrusted and do not establish the file's actual content.

Required before public seller uploads:
- Decide a narrow supported file-type allow-list based on the actual digital products TakiyaHub will sell.
- Enforce it server-side, not only in JavaScript. Storage bucket MIME restrictions can provide a first gate, but file signature/content inspection is still needed for formats where spoofing matters.
- Consider malware scanning/quarantine before a file can be approved or delivered.
- Keep executable/script formats disallowed unless there is a reviewed business need and safe delivery model.
- Add tests for allowed types, spoofed MIME, disallowed extensions/content, and size boundaries.

No allowed-type list was invented in this audit.

### D2 — Metadata can be edited without checking actual object metadata (medium)
The seller metadata UPDATE policy checks ownership, seller role/status, and product-folder prefix. It does not prove that the replacement object's actual size/content type matches the supplied `byte_size` and `mime_type`. Migration 007 proves that an object exists, but does not compare its Storage metadata to the public metadata row.

Required:
- Treat client-supplied `original_name`, `mime_type`, and `byte_size` as display metadata, not security evidence.
- Derive/verify actual object metadata in a trusted server-side path or trigger/function using authoritative Storage metadata.
- Add tests for mismatched metadata, missing object, wrong bucket, wrong product folder, and uploader mismatch.
- Ensure any replacement flow cannot leave a published product pointing at a missing or unverified object.

### D3 — No malware/quarantine workflow (medium; operational release blocker)
The source has no visible quarantine state or malware scanning workflow. Private storage prevents public listing but does not make an uploaded file safe to download.

Required:
- Add a pending/quarantined state and a trusted scan/approval step, or document and enforce a deliberately limited safe file policy.
- Only release files after successful checks.
- Record scan outcome, scanner/version, and timestamp for auditability.

### D4 — Download entitlement is checked before signed URL creation, but runtime lifecycle remains untested (medium)
The main frontend uses a 60-second signed URL after an entitlement RPC. The database function checks order status at the time of the RPC, but a signed URL remains usable until expiry if an order is refunded/cancelled after issuance. There is no tested revocation behavior.

Required:
- Decide whether refund/cancellation must revoke future downloads and how already-issued short-lived URLs are handled.
- Implement the full refund lifecycle before claiming refund-based entitlement revocation.
- Test cross-customer access, unpaid/cancelled/refunded orders, repeated downloads, expired links, and refund immediately after URL issuance.

### D5 — File replacement cleanup is best-effort (low/medium)
The browser uploads the new object, upserts metadata, then attempts to delete the previous object. If cleanup fails, the UI reports the orphan, but there is no automated reconciliation process.

Required:
- Add a scheduled/admin reconciliation report for orphaned objects and metadata rows.
- Never delete an object still referenced by a current product-file row.
- Test failed cleanup and retry behavior.

## Order write privilege draft review
The draft `supabase/ops/drafts/order_write_privilege_hardening.sql` revokes INSERT/UPDATE/DELETE from anon/authenticated on `orders`, `order_items`, and `seller_applications`.

The existing core migration already:
- grants only SELECT on these tables to authenticated (and SELECT on products to anon);
- provides no direct insert/update/delete grants for these three tables;
- explicitly states that order writes are unavailable directly and are handled through guarded RPCs.

Therefore, the draft is defense-in-depth but currently redundant against the grants in migrations 001–003. Do not apply it as a standalone change. Keep it as a reference only, or remove it after owner review. Re-check effective privileges in the isolated canonical database before deciding whether any additional revoke is needed, including inherited role grants and default privileges.

## Release gate additions
Before enabling seller file uploads or digital delivery:
- [ ] Select and document permitted file types.
- [ ] Enforce server-side file type/content validation and size limits.
- [ ] Add quarantine/scanning or an approved limited-format alternative.
- [ ] Verify Storage object metadata against product_files metadata.
- [ ] Test seller ownership and cross-seller isolation.
- [ ] Test missing, wrong-bucket, wrong-folder, and orphaned objects.
- [ ] Test buyer entitlement for unpaid, cancelled, paid, processing, completed, and refunded orders.
- [ ] Test short-lived signed URL expiry and refund/cancellation edge cases.
- [ ] Add orphan cleanup/reconciliation without deleting referenced files.
- [ ] Run all tests only in an isolated canonical schema after schema reconciliation.

## Status
Source review completed. This is not a penetration test or runtime verification. No live database, storage bucket, user account, payment, payout, or production setting was changed. Seller uploads and digital delivery must remain disabled until the release blockers are addressed and tested.


## Revision 2 — frontend transfer fail-closed guard

The main frontend now defines `DIGITAL_FILE_TRANSFER_ENABLED = false`. Both upload and download handlers return a Bengali explanation before making any Storage/RPC transfer request while this flag is false. The seller account no longer renders an upload control, and customer order history no longer renders a download action. The seller product form explains that uploads are paused pending server-side validation and security tests.

This is a deliberate safety gate, not a completed upload/download implementation. The following remain required before changing the flag:
- owner-approved file-type allow-list for the actual digital products sold;
- server-side validation of file signature/content, extension, actual size and MIME;
- quarantine/scanning or an explicitly reviewed restricted-format alternative;
- verified private-bucket policies and object metadata integrity;
- current-state entitlement checks covering payment, refund/chargeback, product publication and seller status;
- isolated cross-user, replay, expiry, concurrency and signed-URL tests;
- browser smoke tests against the canonical schema.

The source changes were committed in `c9656a64d7d2973f537fe1e7e74b339366415ab0` (`app.js`) and `565cbe573cc24417e4153b69ee25ee0659c9ee8e` (`index.html`). GitHub returned no push workflow runs for the latest commit at the time of this check; no CI pass is claimed. No database or Storage configuration was changed.
