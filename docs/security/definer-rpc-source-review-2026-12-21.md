# SECURITY DEFINER RPC source and grant review

Date: 2026-12-21  
Project: canonical TakiyaHub Supabase project `botosranvfrifjfudbtc`  
Method: read-only catalog inspection of live function definitions and ACLs. No database writes or privilege changes were made.

## Scope

The 14 authenticated-callable SECURITY DEFINER functions previously surfaced by the Supabase security advisor were inspected in `pg_get_functiondef` and `pg_proc.proacl`.

All 14 functions have an explicit ACL granting EXECUTE to `authenticated` and the owner role; none of the inspected ACLs grants EXECUTE to `anon`. This is an intentional authenticated RPC surface, not by itself proof of a vulnerability. The functions use an empty search_path and schema-qualified object references.

## Source-level authorization observations

| Function | Source-level guard / ownership boundary |
|---|---|
| `admin_advance_order` | Requires `public.is_admin()`; restricts order status transitions and locks target order. |
| `admin_review_seller_payout` | Requires authenticated active admin; locks request; approval and paid settlement require distinct admins; settlement requires verified external reference and sufficient seller liability. |
| `apply_as_seller` | Requires authenticated active account; disallows seller/admin roles; serializes per-user applications and validates required fields. |
| `can_read_digital_product_file` | Returns false without auth/valid product UUID; requires own paid order, verified payment, published digital product, active seller. |
| `cancel_seller_payout_request` | Updates only a request owned by `auth.uid()` in requested state. |
| `cancel_unpaid_order` | Updates only an order owned by `auth.uid()` in pending-payment state. |
| `create_order` | Requires active customer role; validates item array, quantities, published product and active seller; reads prices/sellers from DB; prevents self-purchase. |
| `get_entitled_product_file` | Requires auth; returns file metadata only where caller owns a paid/processing/completed order with verified payment for the product. |
| `get_seller_order_items` | Requires active seller and filters all returned items by `seller_id=auth.uid()`. |
| `get_seller_payable_summary` | Requires active seller and aggregates only ledger accounts owned by `auth.uid()`. |
| `is_admin` | Returns only whether `auth.uid()` maps to an active admin profile. |
| `request_seller_payout` | Requires active seller; locks own payable account; subtracts outstanding requested/approved reservations; rejects amount above available balance. |
| `review_product_listing` | Requires active admin; locks pending listing; checks seller is active and, for digital files, requires a matching private Storage object. |
| `review_seller_application` | Requires active admin; locks pending application; checks applicant active and required business evidence before role promotion. |

## Remaining validation (not yet closed)

1. Execute adversarial runtime tests with real JWT claims for anon, customer, seller A, seller B, inactive account, admin A, admin B, wrong-role, revoked-role/stale-token and cross-user UUID attempts.
2. Verify Storage bucket policies and signed-download flow end-to-end, including object ownership, path traversal attempts, MIME/size constraints and expiry.
3. Review trigger/RLS interactions and all referenced helper functions independently; a source guard alone does not prove the entire call graph is safe.
4. Re-run Supabase security/performance issue checks after any approved schema change.

## Release decision

This is a source-and-grant review only, not an independent penetration test or runtime authorization certification. Do not revoke authenticated EXECUTE grants wholesale: the frontend relies on these RPCs and each function has a specific authorization boundary. Do not apply any live changes based on this document alone.

## Follow-up source review — 2026-12-21

A second pass traced the callable functions into their table policies, triggers, and downstream helpers. This was a source review against the branch head, not a live catalog re-query.

### Call-chain findings

- **Identity and Admin boundary:** `is_admin()` reads the current `profiles` row for `auth.uid()` and requires both `role='admin'` and `is_active=true`. Admin RPCs call this helper rather than trusting a client-supplied role claim. The stale-Admin-JWT regression now verifies immediate loss of Admin access after the authoritative profile role changes.
- **Order creation:** `create_order` accepts only an active customer, parses a bounded JSON item array, rejects duplicate IDs and invalid quantities, locks product/seller rows for share, and derives price, seller, currency and totals from published database rows. It does not accept client totals or seller IDs. `cancel_unpaid_order` is scoped to the caller's own pending-payment order.
- **Seller projections and balances:** `get_seller_order_items` and `get_seller_payable_summary` check the current active seller profile and filter by `auth.uid()`. The order projection omits buyer contact details and other sellers' lines. Payout requests lock the seller payable account before calculating outstanding reservations; a unique open-request index provides a second concurrency guard.
- **Payout administration:** `admin_review_seller_payout` locks the request, requires an active Admin, enforces distinct approver/payer identities, validates the external reference, checks the seller liability balance, and writes the journal and status transition in one transaction. The payout event trigger is SECURITY DEFINER only for append capture; event mutation is rejected and client insert/update/delete grants are absent.
- **Digital file entitlement:** `can_read_digital_product_file` safely rejects null/malformed product-folder identifiers and requires the caller's own verified paid order, eligible order status, published digital product, and active seller. The Storage read policy separately scopes the object to the private product bucket and product UUID folder. `get_entitled_product_file` returns only file metadata for the caller's own qualifying order; it does not expose payment records.
- **Seller evidence and listing approval:** product listing approval checks active seller status and, for digital files, joins file metadata to the actual private Storage object. Seller application approval now additionally verifies the exact private evidence object exists; a metadata-only row is insufficient.
- **Function hardening:** the branch's ACL regression checks the exact authenticated SECURITY DEFINER RPC inventory, function ownership mode, empty search_path, and PUBLIC/anon/authenticated EXECUTE expectations. No broad authenticated EXECUTE revocation is recommended because these are intentional application RPCs with per-function guards.

### Runtime evidence already present in the branch

The disposable full-schema CI suite includes adversarial customer/seller/Admin JWT tests, cross-customer order isolation, seller-only order projection, inactive-seller denial, stale-Admin-JWT revocation, product Storage seller-folder isolation, paid-buyer entitlement, unentitled-buyer denial, payout maker-checker, payout event immutability, and duplicate transfer-reference rollback. The latest full Quality workflow passed 7/7 and the combined Refund/Delivery workflow passed on commit `1d748c1ec7125cc8211abbb969d12d9f24086a08`.

### Residual blockers — unchanged

These source/runtime checks do not certify the hosted Supabase Storage HTTP API, actual signed-download expiry, uploaded file byte signatures, hosted Auth email/session delivery, real provider sandbox/webhook behaviour, or production browser deployment. The 14 RPCs have not received an independent third-party penetration test. No live schema change, user creation, provider connection, transfer, merge, or deployment is authorized by this review.

### Additional concurrency review note

- `review_product_listing` locks the pending product row, then reads the seller's active/role state without taking a row lock on `profiles`. A simultaneous Admin deactivation could therefore race the listing approval: the approval may observe the seller as active immediately before the deactivation commits. This is an Admin-vs-Admin concurrency edge case, not a seller privilege escalation, but the stricter pattern is to select the seller profile `FOR SHARE` (as order creation does) before publishing. Track this as a hardening follow-up and add a two-session disposable-Postgres regression before changing the already-applied migration; do not edit or replay the Live migration in place.
- `create_order` checks the buyer's active customer profile without locking that profile row. Concurrent account deactivation could similarly race order-draft creation. Consider `FOR SHARE` on the buyer profile and a two-session test. No payment is captured by this RPC, so this is a lower-severity consistency issue, not a payment authorization bypass.


### Profile-state concurrency hardening draft — 2026-12-21

A disposable-only follow-up draft now replaces `create_order` and `review_product_listing` without editing or replaying applied migrations:

- `create_order` selects the caller's current profile `FOR SHARE` before checking active customer status. A concurrent Admin deactivation must wait for the order-creation transaction, or the order request waits and observes the committed inactive state; it cannot pass a stale active-state read.
- `review_product_listing` selects the seller's current profile `FOR SHARE` before publishing. A concurrent Admin deactivation and listing approval are serialized on the same profile row; approval rejects if deactivation commits first.
- The draft preserves product/seller row locks, database-derived price and seller data, digital-file private Storage object existence checks, rejection-note validation, and existing authenticated-only RPC grants.
- `scripts/test-profile-state-concurrency.sh` adds two independent PostgreSQL sessions for both races and asserts that rejected operations leave no published listing or new order.
- The Quality full-schema job applies this draft only to disposable PostgreSQL and runs the concurrency harness after the adversarial JWT/RLS tests. No Live DDL has been applied.

Latest implementation head at the time of this note: `2ea445493d3f3a693076bfd5d0af4304b2644683`. CI runs `50773082331` (Quality) and `50773082277` (Combined Refund/Delivery) were queued; no pass is claimed until those exact-head runs complete.
