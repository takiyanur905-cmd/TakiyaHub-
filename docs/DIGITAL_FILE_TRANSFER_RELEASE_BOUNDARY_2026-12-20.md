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
