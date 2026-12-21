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
