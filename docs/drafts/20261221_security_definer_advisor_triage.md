# TakiyaHub — Supabase SECURITY DEFINER Advisor Review

**Review type:** Read-only inspection of primary project catalog and Supabase Security Advisor.  
**Date:** 2026-12-21  
**No database changes, grants, migrations, or deployments were performed.**

## Executive result

Supabase Security Advisor reported 14 authenticated-callable SECURITY DEFINER functions. This warning is generic: SECURITY DEFINER functions can be intentional when they enforce authorization internally. Read-only catalog inspection found all 14 have an empty search_path; none of the 14 grants EXECUTE to anon. All 14 are executable by authenticated, which must be intentional and tested per RPC.

## Per-function triage

| Function | Intended caller | Initial disposition |
|---|---|---|
| admin_advance_order(uuid,order_status,text) | Admin | Keep SECURITY DEFINER; verify admin guard and legal status transitions. |
| admin_review_seller_payout(uuid,text,text,text) | Admin | Keep SECURITY DEFINER; verify maker-checker, ledger balancing, idempotency, transfer reference. |
| apply_as_seller(text,text,text,text,text,text) | Signed-in customer | Keep SECURITY DEFINER; verify self-only target identity, pending duplicate lock, input bounds. |
| can_read_digital_product_file(text) | Storage policy/authenticated | Keep only if strictly boolean and no data leakage; consider removing direct RPC EXECUTE only after confirming Storage policy invocation remains functional. |
| cancel_seller_payout_request(uuid) | Signed-in seller | Keep SECURITY DEFINER; update constrained by seller_id=auth.uid() and requested status. |
| cancel_unpaid_order(uuid) | Signed-in customer | Keep SECURITY DEFINER; update constrained by customer_id=auth.uid() and pending_payment. |
| create_order(jsonb) | Signed-in customer | Keep SECURITY DEFINER; validate active customer, products, quantity, pricing from DB, and avoid client-supplied amounts. |
| get_entitled_product_file(uuid) | Signed-in entitled customer | Keep only with strict entitlement and deliverables-only path filtering. Current live definition needs comparison against the un-applied Draft; do not assume draft is live. |
| get_seller_order_items() | Active seller | Keep SECURITY DEFINER; query is scoped to order_items.seller_id=auth.uid(). |
| get_seller_payable_summary() | Active seller | Keep SECURITY DEFINER; seller-specific ledger scope; verify liability account/currency filters and no cross-seller rows. |
| is_admin() | Authenticated helper | Keep only as boolean role check; do not expose profile data. |
| request_seller_payout(bigint,text) | Active seller | Keep SECURITY DEFINER; seller-scoped balance, reservations and row locking must remain. |
| review_product_listing(uuid,boolean,text) | Admin | Keep SECURITY DEFINER; admin gate exists. Live body currently accepts a digital file path under product root (product_id/%), not strictly deliverables. The stricter lifecycle SQL is still a Draft. |
| review_seller_application(uuid,boolean,text) | Admin | Keep SECURITY DEFINER; admin gate and required credential document check exist. Verify target profile cannot be changed by caller input. |

## Important finding — Digital product approval

The primary database's currently installed review_product_listing definition checks for a real Storage object but accepts any path beginning <product_uuid>/. It does not yet require <product_uuid>/deliverables/.

The newer lifecycle guard SQL exists only on the GitHub Draft branch. It has NOT been applied. Therefore the live approval boundary remains weaker than the proposed Draft boundary.

Similarly, the live get_entitled_product_file definition must not be assumed to include the Draft's deliverables-only filter until migration is applied and verified.

## Why blanket REVOKE is not recommended

Revoking EXECUTE from all 14 would break expected customer/seller RPCs and may break Storage policy evaluation of the boolean helper. The right remediation is least privilege per function:
1. Keep authenticated EXECUTE only for RPCs used by the frontend or Storage policy.
2. Keep admin checks inside admin-only functions even if frontend hides buttons.
3. Keep service-role-only payment posting inaccessible to authenticated/anon.
4. Remove PUBLIC/anon grants where unnecessary; verify actual ACLs and inherited role grants before changing.
5. For helper functions, evaluate exposure separately from policy invocation. A helper can be callable without returning sensitive data, but direct-call abuse and resource exhaustion still need rate/logic review.

## Tests required before any grant changes

- Non-admin authenticated user cannot advance orders, review seller applications, review products, or administer payouts.
- Admin can perform only allowed state transitions and maker-checker rules.
- Seller A cannot cancel, read, or request payout against Seller B's rows.
- Customer A cannot cancel Customer B's unpaid order or read Customer B's digital entitlement.
- Caller cannot forge order price, seller, commission, payment verification, or ledger entries.
- Payment-posting function rejects authenticated and anon roles; only trusted payment backend succeeds.
- Storage policy can still invoke entitlement helper after any proposed ACL change.
- Direct RPC calls to helper functions reveal only boolean/authorized result and cannot enumerate private file paths.
- Catalog test confirms each function has empty search_path, expected owner, expected ACL, and no unexpected PUBLIC/anon execution.

## Release decision

No automatic grant revocations were made. No SQL fix is applied to production. The next safe step is to build a function-by-function ACL matrix from exact proacl and frontend call sites, then draft only narrowly scoped changes. Keep all live operations gated until isolated role-based tests pass.

## Exact ACL and dependency verification (read-only)

For each of the 14 Advisor findings, catalog ACL was exactly:
- Owner: postgres
- EXECUTE: postgres and authenticated
- PUBLIC EXECUTE: false
- anon EXECUTE: false
- search_path: empty

No extra PUBLIC or anon grant was found on these 14 functions. The app.js frontend directly calls the following RPCs: get_seller_payable_summary, get_seller_order_items, get_entitled_product_file, create_order, apply_as_seller, request_seller_payout, cancel_seller_payout_request, cancel_unpaid_order, admin_review_seller_payout, admin_advance_order, review_seller_application, and review_product_listing.

The two helpers are not called directly by app.js:
- is_admin() is referenced by numerous RLS policies on profiles, seller_applications, products, orders, order_items, ledger tables, payment_records, product_files, seller payout tables/events, order status events, seller application documents, and Storage objects.
- can_read_digital_product_file(text) is referenced by the Storage object read policy.

**ACL conclusion:** Do not revoke authenticated EXECUTE from is_admin() or can_read_digital_product_file() as a superficial response to the warning; their RLS policy call sites need function execution permission. Do not revoke from the 12 frontend RPCs either. The current ACL already excludes PUBLIC and anon. No grant-change SQL Draft is justified by this evidence.

## Corrected risk classification

The 14 findings are 12 application RPCs called from app.js plus 2 policy helpers. Among the 12 app RPCs, four are admin-only (admin_advance_order, admin_review_seller_payout, review_product_listing, review_seller_application), and eight are customer/seller workflows or reads. Both helpers are boolean authorization functions. The generic Advisor warning is therefore expected for this architecture; the main remaining work is role-based negative testing and function-specific logic review, not blanket revocation.
