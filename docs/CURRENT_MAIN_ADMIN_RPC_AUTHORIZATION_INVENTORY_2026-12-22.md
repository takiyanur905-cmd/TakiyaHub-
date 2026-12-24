# Current-main Admin RPC authorization inventory — 2026-12-22

## Status and boundaries

This is a source-derived authorization inventory for the repository's current `main` branch, not a live Supabase inspection. It does not change roles, grants, RLS, RPC bodies, user data, or production resources. It complements (does not replace) the product-owner decision gate in PR #56.

The canonical current-main profile model is still `customer | seller | admin`, with an `is_active` flag. The server-side `public.is_admin()` check requires the authenticated profile to be active and have role `admin`. A browser-hidden Admin panel is only presentation; it is not an authorization boundary.

## RPCs invoked by the current frontend

The inventory below is based on `app.js` RPC call sites and the current migration/test source. Calls guarded by frontend constants set to `false` are listed as dormant/disabled, not as working production features.

| RPC | Frontend purpose | Authorization boundary evidenced in source | Role-model implication |
|---|---|---|---|
| `apply_as_seller(text,text,text,text,text,text)` | Submit seller application | Authenticated caller; function derives applicant identity from session | Customer self-service; no admin privilege |
| `review_seller_application(uuid,boolean,text)` | Approve/reject seller application | `is_admin()` in privileged function | Seller-operations/admin permission |
| `review_product_listing(uuid,boolean,text)` | Approve/reject product listing | `is_admin()` in privileged function | Content/catalog moderation permission |
| `admin_advance_order(uuid,order_status,text)` | Advance order status | `is_admin()`; constrained transition and actor-attributed status event | Order-operations permission |
| `request_seller_payout(bigint,text)` | Seller requests payout | Authenticated seller-scoped request | Seller self-service |
| `cancel_seller_payout_request(uuid)` | Seller cancels own pending request | Authenticated owner-scoped request | Seller self-service |
| `admin_review_seller_payout(uuid,text,text,text)` | Approve/reject payout; settlement path exists in source but UI is fail-closed | Admin check and maker-checker separation in the active migration/test contract | Finance permission; approval and settlement must remain separate actors |
| `get_seller_payable_summary()` | Seller payable summary | Seller-scoped data access | Seller self-service/read |
| `get_seller_order_items()` | Seller order items | Seller-scoped data access | Seller self-service/read |
| `create_order(jsonb)` | Customer order creation | Authenticated customer/session ownership and server-side order rules | Customer self-service |
| `cancel_unpaid_order(uuid)` | Customer cancels unpaid order | Authenticated order-owner check | Customer self-service |
| `get_entitled_product_file(uuid)` | Resolve eligible digital file | Authenticated entitlement check; refund-aware draft is not yet merged/live | Customer entitlement read |
| `request_account_reactivation(text)` | Request own account reactivation | Authenticated self-service request | Customer self-service |
| `request_account_deletion(text)` | Request own account deletion | Authenticated self-service request | Customer self-service |
| `cancel_account_deletion(uuid)` | Cancel own deletion request | Authenticated owner-scoped request | Customer self-service |
| `admin_review_account_lifecycle_request(uuid,text,text)` | Review lifecycle request | Admin RPC call; verify exact server-side guard against current migration before role split | Account-support permission |
| `admin_set_account_status(uuid,boolean,text)` | Activate/deactivate account | Admin RPC call; verify exact server-side guard against current migration before role split | Account-support permission |
| `request_order_refund(...)`, `admin_review_order_refund(...)`, `admin_complete_order_refund(...)` | Refund workflow | Frontend constants disable request/completion; refund feature must not be treated as operational | Refund/finance permissions require explicit design and maker-checker |
 
## SECURITY DEFINER surface in the current-main regression allowlist

The current regression test `supabase/tests/security_definer_rpc_acl_runtime.sql` explicitly expects these authenticated-callable SECURITY DEFINER RPCs:

- `admin_advance_order(uuid, public.order_status, text)`
- `admin_review_seller_payout(uuid, text, text, text)`
- `apply_as_seller(text, text, text, text)`
- `can_read_digital_product_file(text)`
- `cancel_seller_payout_request(uuid)`
- `cancel_unpaid_order(uuid)`
- `create_order(jsonb)`
- `get_entitled_product_file(uuid)`
- `get_seller_order_items()`
- `get_seller_payable_summary()`
- `is_admin()`
- `request_seller_payout(bigint, text)`
- `review_product_listing(uuid, boolean, text)`
- `review_seller_application(uuid, boolean, text)`
- `seller_record_service_event(uuid, text, text, text)`

The same test separately allowlists backend-only SECURITY DEFINER helpers:

- `record_verified_order_payment(uuid, text, text, bigint, bigint, text)`
- `record_digital_access_grant(uuid, text, text)`
- `order_item_has_settled_refund(uuid)`

It checks fixed empty `search_path`, no PUBLIC/anon execute, no unexpected authenticated-callable SECURITY DEFINER functions, and service-role access for the backend-only helpers. PR #55 adds the owner-role allowlist. These are disposable-CI assertions; they do not prove hosted database grants or ownership.

## Proposed least-privilege capability map — draft only

| Capability | Operations that would belong here | Separation / guardrail |
|---|---|---|
| `seller_application_review` | Review seller applications | Cannot grant self a seller role; immutable actor/reason audit |
| `catalog_moderation` | Review product listings and content | No payout, ledger, or account deletion access |
| `order_operations` | Advance order states and inspect operational queue | No payment capture, refund settlement, or payout settlement |
| `account_support` | Review reactivation/deletion requests; suspend/reactivate accounts | No finance ledger or payout access; destructive processing remains a separate backend workflow |
| `finance_refund_review` | Review refund requests | Review is not external payment execution; completion must require verified provider evidence and a distinct actor |
| `finance_payout_approval` | Approve/reject seller payout requests | Approver cannot settle the same payout |
| `finance_payout_settlement` | Record verified external payout settlement | Different actor from approver; provider reference and balanced ledger required |
| `admin_role_management` | Grant/revoke admin capabilities | Trusted operator only; no browser self-escalation; audited and preferably separate from routine admin |

This is a suggested capability boundary, not an approved role-name or permission decision. Do not implement it until the product owner confirms whether the platform will use named roles, capabilities, or another explicit model.

## Important source-review caveats

1. Frontend RPC call sites alone do not prove server authorization. Each function body and its grants/RLS must be checked before implementation.
2. Current-main lifecycle RPCs are present in the frontend and migration, but are not in the current SECURITY DEFINER allowlist. Do not assume they are SECURITY DEFINER; their actual language/security mode and authorization checks must be preserved from the migration.
3. Refund RPC call sites are guarded by disabled frontend flags. The frontend's presence of a call does not mean the database API exists or that refund processing is enabled.
4. The standalone `admin.html` is a demo prototype and is not an operational Admin console.
5. Historical Staging roles and schema are a different schema generation. Do not copy them into current main without an explicit migration and product decision.
6. No hosted Supabase JWT, RLS, grants, or browser session integration was exercised for this inventory.

## Next implementation gate

Before any role split, create an exact function-by-function server authorization table from the current migration definitions (including direct table SELECT policies used by Admin queues), then map each function to a capability and add negative tests for every unauthorized role. Preserve the existing `is_active` check and actor-separation controls. Keep all changes in disposable CI until the product owner approves the capability model.
