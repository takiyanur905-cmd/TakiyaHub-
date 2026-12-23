# Digital file transfer release boundary — 2026-12-20

**Status: upload and download are intentionally disabled in the main frontend.**

## Current source contract

- `DIGITAL_FILE_TRANSFER_ENABLED` is explicitly `false`.
- Upload handler exits before reading the selected file or calling Storage.
- Download handler exits before calling the entitlement RPC or creating a signed URL.
- Seller form disables the digital-file delivery option and explains why.
- Buyer-facing order history explains that downloads are temporarily unavailable.
- CI now checks this fail-closed behavior so a later edit cannot silently enable browser-based file transfer.

## Why it remains disabled

The current main implementation is not yet a verified server-side delivery system. Browser-side file size and MIME checks are not security controls. The existing staging Edge Function uses a different bucket and delivery schema and is not a drop-in replacement.

## Activation requirements

1. Select and reconcile one canonical database schema.
2. Implement server-side upload validation: size, MIME allow-list, extension and file signature.
3. Keep the bucket private and verify exact object ownership/path.
4. Authorize downloads server-side against the current authenticated customer and current payment/order/refund/suspension state.
5. Define expiry, download count, concurrency and replay behavior; update counters atomically.
6. Restrict CORS to exact production origins.
7. Test anonymous denial, cross-customer denial, pending/unpaid denial, eligible paid download, revocation, expiry, limit exhaustion, concurrent requests, replay, invalid files and signed URL expiry.
8. Run isolated browser tests against a controlled test environment.
9. Only then review and explicitly approve activation.

No live schema change, deployment, payment activation or file transfer was performed.


## Revision 2 — current entitlement revalidation in database source

A source audit found that the earlier buyer Storage read policy and `get_entitled_product_file` RPC relied mainly on the order status. That was insufficient: an order can remain in a paid-like state while its payment record is refunded or otherwise no longer verified, or while the product/seller becomes unavailable.

The unexecuted main migration source now requires the buyer path to re-check all of the following at access time:
- a matching `payment_records` row with `status='verified'`;
- payment amount and currency exactly matching the order;
- the order belongs to the authenticated buyer and is in an eligible paid-like state;
- the requested product is a `digital_file` and is currently `published`;
- the seller profile still has role `seller` and is active.

Both the Storage buyer-read policy and the `get_entitled_product_file` RPC apply these conditions. This is deliberately conservative: a partially refunded payment is not treated as verified access until a documented partial-refund entitlement policy exists.

The static Storage source checker and SQL Release Gate assertions were expanded to require these conditions. These are source changes only; the migration has not been applied and the SQL Release Gate has not been executed in PostgreSQL. Digital upload/download remains disabled in the frontend pending SQL parsing, isolated RLS/JWT tests, signed-URL expiry/revocation tests, and independent review.


## Revision 3 — Storage RLS and payment-record visibility

A second-order RLS issue was identified while tightening the buyer Storage policy: `payment_records` is intentionally admin-readable only. A direct join from a buyer's Storage RLS policy would therefore be filtered by payment-record RLS and deny legitimate buyers even when their order is paid.

The migration now introduces a narrowly scoped `SECURITY DEFINER` predicate, `can_read_digital_product_file(text)`, which:
- accepts only the product-folder segment and safely returns false for malformed UUID text;
- uses the caller's `auth.uid()` to match the customer;
- checks verified payment status, exact amount/currency match, eligible order state, current published digital-file listing, and active seller role;
- returns only a boolean, never payment or file metadata;
- has a fixed empty search path, is revoked from PUBLIC/anon, and is executable only by authenticated users.

The buyer Storage read policy calls this predicate. The separate entitlement RPC independently rechecks the same current-state conditions. The source checker and SQL Release Gate now assert the helper's security-definer/search-path/grant contract and that the Storage policy calls it.

Still not validated: PostgreSQL parsing/application, actual function ownership and RLS bypass behavior, JWT user isolation, Storage signed-URL creation/expiry, and concurrent/refund-state tests. Digital transfer remains disabled. No database was changed.



## Revision 4 — item-specific settled-refund revocation (2026-12-22)

The refund-aware entitlement draft is now covered by disposable PostgreSQL runtime tests. The draft changes the buyer read predicate and entitlement RPC to match a completed refund to the exact `order_item_id`, rather than revoking every digital product in the same order. The payment row may remain `partially_refunded`; access is decided per item.

Verified in the latest PR #54 CI at commit `41e4b9d24d0af3aeb650b414f9c13a22068ffd1e`:
- Before refund, the isolated buyer can read both digital objects in one paid order through the test Storage RLS table.
- After a simulated completed refund for the first item, the refunded item's object is denied by Storage RLS and its entitlement RPC returns no file.
- The non-refunded sibling item's object remains readable and its entitlement RPC still returns the file.
- The simulation updates only disposable CI fixtures; it does not call a payment provider or complete a real refund.
- Combined refund/delivery runtime workflow passed 1/1; Quality workflow passed 7/7.

This is stronger database-source/runtime evidence, but it is not hosted Supabase Storage API evidence. Still outstanding before activation:
1. Apply the exact reviewed draft only to an approved, isolated hosted staging project after its schema/migration crosswalk and backup/restore are verified.
2. Use two synthetic buyers and a two-item digital order to test real Storage API reads before and after refund; confirm only the selected item is revoked.
3. Verify the entitlement RPC and Storage policy under real JWT identities, including anonymous, other-buyer, inactive-buyer, inactive-seller, and admin/seller paths.
4. Test signed URL expiry and the documented exposure window for a URL issued before entitlement revocation.
5. Independently review SECURITY DEFINER ownership, RLS bypass behavior, grants, and policy composition on the hosted target.

The draft remains unmerged and unapplied. Digital upload/download remains disabled. No hosted database, Storage object, Auth account, deployment, provider, or payment was changed by this work.

## Revision 5 — selected hosted project read-only policy cross-check (2026-12-22)

A fresh read-only inspection of the selected project `sgtxegownblxckdxlmbs` confirms the release blocker is present in the hosted schema, not only in older notes:

- The hosted `storage.objects` SELECT policy `takiyah_private_read` delegates buyer access to `can_read_digital_product_file(folder)`.
- The hosted helper checks authenticated customer ownership, eligible order status, a verified payment whose amount/currency match the order, published digital product state, and active seller role.
- The hosted helper does **not** check a settled refund against the exact `order_item_id`.
- The hosted `get_entitled_product_file(uuid)` RPC repeats the order/payment/product/seller checks but also has no settled-refund or exact-item revocation check.
- Both functions are owned by `postgres`, use an empty `search_path`, are not executable by `anon`, and are executable by `authenticated`.
- The hosted payment-record read policy remains admin-only; the Storage policy uses the SECURITY DEFINER helper rather than a direct buyer-side payment-record join.

This confirms the draft's item-specific refund-aware entitlement behavior is **not yet present on the selected hosted project**. The current policy therefore remains a release blocker. Do not manually edit the hosted functions or policies and do not apply the draft until the migration-version/checksum crosswalk, isolated staging target, backup/restore evidence, and separate approval are complete.

This inspection was read-only. No DDL, migration, Auth, Storage object, data, deployment, payment, refund, or payout mutation was performed.
