# Main Supabase SECURITY DEFINER warning review — 2026-12-21

**Project:** TakiyaHub Main (`botosranvfrifjfudbtc`)
**Method:** Read-only catalog inspection and Supabase Security Advisor warning review.
**No database changes were made.**

## Advisor result

Supabase Security Advisor reports 14 instances of the warning `authenticated_security_definer_function_executable`. This is a warning about signed-in users being able to invoke SECURITY DEFINER functions through the exposed API schema. It is not, by itself, proof of an authorization bypass.

For all 14 inspected functions:
- `anon` does not have EXECUTE privilege.
- `authenticated` has EXECUTE privilege.
- Function definitions use an empty `search_path` setting.
- Function bodies were inspected for authentication, role, ownership, or entitlement checks.

## Per-function review

| Function | Observed gate | Static review result |
|---|---|---|
| `admin_advance_order` | `is_admin()`, permitted status transitions, row lock | Admin-gated |
| `admin_review_seller_payout` | authenticated admin, state checks, distinct approver/confirmer, row lock, balanced ledger journal | Admin-gated; maker-checker check present |
| `apply_as_seller` | authenticated active account, role restrictions, advisory lock, input validation | User-scoped |
| `can_read_digital_product_file` | requires `auth.uid()`, checks customer ownership and paid order entitlement | User-scoped boolean helper |
| `cancel_seller_payout_request` | request seller must equal `auth.uid()`, requested state only | Owner-scoped |
| `cancel_unpaid_order` | order customer must equal `auth.uid()`, pending-payment state only | Owner-scoped |
| `create_order` | active customer role, product availability, seller status, quantity/price validation | Customer-gated |
| `get_entitled_product_file` | requires authenticated user and matching customer/order/product entitlement | Entitlement-gated |
| `get_seller_order_items` | active seller role and `order_items.seller_id=auth.uid()` | Seller-scoped |
| `get_seller_payable_summary` | active seller role and ledger accounts filtered to `auth.uid()` | Seller-scoped |
| `is_admin` | returns true only for active admin profile matching `auth.uid()` | Role-check helper |
| `request_seller_payout` | active seller role, positive amount, ledger lock, reserved balance check | Seller-scoped; serializes on seller liability account |
| `review_product_listing` | `is_admin()`, pending-state lock, active seller and real Storage object checks | Admin-gated |
| `review_seller_application` | `is_admin()`, pending-state lock, active account and required credential evidence | Admin-gated |

## Result and limitations

No direct anonymous execution grant or obvious missing caller-identity check was found in these 14 inspected definitions. Therefore the advisor warnings should not be “fixed” by blanket-revoking authenticated EXECUTE: that would break intended customer, seller, and admin workflows.

This was a static SQL/catalog review, not a live role-impersonation or penetration test. In particular, the following still require disposable-database tests with real role claims:
- cross-user attempts against seller/customer RPCs;
- ordinary authenticated users attempting admin RPCs;
- same-admin payout approval and settlement attempts;
- concurrent payout requests and ledger balance reservation;
- item-level refund entitlement after forward-only migration `20261221100000`.

## Release-gate note

Keep the advisor warnings visible and documented. Resolve them by verifying the intended access model and adding negative authorization tests, not by indiscriminately removing grants. The missing exact SQL sources for the two Main-only migrations remain a separate release blocker. No live changes, PR merge, or deployment were performed.
