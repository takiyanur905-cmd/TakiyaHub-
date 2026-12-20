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
