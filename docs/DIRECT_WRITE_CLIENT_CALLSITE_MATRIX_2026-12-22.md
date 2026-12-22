# Direct-write client call-site matrix — 2026-12-22

## Scope

Reviewed current `main` browser client `app.js` and the current-main SQL migration/test files. This is a source-only inventory. It distinguishes direct PostgREST writes from RPC calls and does not claim hosted RLS/ACL behavior.

## Verified browser call sites

| Feature | Browser operation | Direct table write? | Security boundary to test |
|---|---|---:|---|
| Profile display | `profiles.select(...)` | No | Owner/admin SELECT RLS |
| Admin user list | `profiles.select(...)` | No | Admin SELECT RLS |
| Product submission | `products.insert(payload)` | Yes | Seller ownership, active seller, allowed initial status, non-seller denial |
| Admin account enable/disable | `rpc('admin_set_account_status', ...)` | No | Admin-only RPC, reason, last-Admin protection, audit event |
| Admin lifecycle approve/reject | `rpc('admin_review_account_lifecycle_request', ...)` | No | Admin-only RPC, pending-only transition, reason and reviewer audit |
| Owner deletion cancellation | `rpc('cancel_account_deletion', ...)` | No | Owner-only RPC, pending/approved deletion only |
| Customer lifecycle request | `rpc('request_account_reactivation', ...)`, `rpc('request_account_deletion', ...)` | No | Authenticated owner and input validation |
| Admin lifecycle queue | `account_lifecycle_requests.select(...)` | No | Admin SELECT RLS; owner query remains scoped to own user |
| Seller application review | `rpc('review_seller_application', ...)` | No | Admin-only RPC, pending-only, reviewer audit |
| Product moderation | RPC path; no direct moderation write in inspected app.js | No | Admin-only review RPC and status transition |

The Admin UI currently uses RPCs for account status and lifecycle decisions. It does not directly update `profiles` or `account_lifecycle_requests` in the inspected `app.js`. Therefore, a proposal to revoke authenticated UPDATE on `account_lifecycle_requests` does not appear to conflict with these current browser call sites, but all other clients/integrations and the complete deployed frontend must still be checked before changing grants.

The Admin profile list is read-only. The inspected UI has no Admin role-change control. A role-management RPC and capability model are not current UI requirements; do not add them without explicit product-owner approval.

## Direct product INSERT path

The seller product form constructs a row with the signed-in user's ID, a generated slug, price in minor units, delivery type and initial status `pending_review`, then calls `products.insert(payload)`. The database remains the authority. Required negative tests:
- customer cannot insert a product;
- inactive seller cannot insert;
- seller cannot insert for another seller ID;
- seller cannot insert with `published` or other privileged status;
- active seller can submit a valid allowed listing;
- seller cannot update another seller's product or move a listing into a privileged state.

Do not replace this path with an RPC unless product-owner approval or a demonstrated security defect requires it.

## Proposed disposable-Postgres test additions

1. **Profile ACL:** assert authenticated has no table-level or column-level ability to change protected fields through direct DML; test self display-name/phone update and cross-user denial. Current schema grants table-level UPDATE and relies on a trigger for role/status, so record the present behavior separately from any proposed ACL change.
2. **Lifecycle direct UPDATE:** prove owners can only cancel their own eligible deletion request; prove owners cannot alter reason, user_id, request_type, reviewer, admin note, schedule or completion fields. Add a direct Admin UPDATE test to document current generic-Admin behavior; do not silently redefine expected Admin permissions until the role/permission decision is approved.
3. **Product direct INSERT/UPDATE:** verify all policy predicates and table privileges with real authenticated JWT subjects.
4. **RPC audit paths:** verify Admin status changes and lifecycle decisions create correct actor/reason/time records; verify non-Admin RPC calls fail.
5. **No bypass:** ensure a direct PostgREST-style update cannot produce an Admin-only state transition without the same server-side checks and audit guarantees as the RPC.

## Correct interpretation

- RLS policy definitions do not grant SQL privileges. Always inspect both ACL and policy.
- A UI call site is not proof of server-side authorization.
- A source-level absence of a direct write in `app.js` is not proof that no other client, integration, or privileged operator uses it.
- The current generic `admin` role is still broad. This matrix does not create granular roles or restrict Admin permissions.

## Safety

No schema, grant, RLS, RPC, frontend, data, hosted Supabase, or production change. No merge/deploy. All proposed runtime tests must run only in disposable CI PostgreSQL until isolated TakiyaHub staging is explicitly authorized.
