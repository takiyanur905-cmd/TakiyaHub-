# Admin direct-write and mutation surface inventory — 2026-12-22

## Scope and evidence level

This document reviews current `main` migration grants, RLS write policies, triggers, and the Admin-facing frontend. It is a source review only; no live Supabase behavior is asserted. It is documentation-only and does not change schema, grants, policies, data, or production.

## Findings

### 1. Profiles: broad table UPDATE grant, with trigger-level protection

Current main grants `SELECT, UPDATE` on `public.profiles` to `authenticated`. RLS permits updates to the caller's own profile or any profile when `public.is_admin()` is true. The trigger blocks non-Admin changes to `role` and `is_active`; the later account-lifecycle migration strengthens status changes with a reason and protects the last active Admin.

Current columns are `id, display_name, phone, role, is_active, created_at, updated_at`. For ordinary self-service, only `display_name` and `phone` should be writable. The broad table-level grant means this boundary depends on trigger logic to reject protected-column changes. This is currently source-protected, but it is less explicit than column-level grants.

Admin role changes are not required to use a dedicated audited role-management RPC. An active Admin can update profile role through the direct table path because the trigger permits Admin role changes. The inspected trigger requires an audited reason for status changes, but does not require a reason or create a dedicated role-change audit event for role changes. This is a high-priority governance gap if Admin role membership is to be least-privilege controlled.

### 2. Seller applications: direct update not granted to authenticated

The core migration defines an Admin-only UPDATE RLS policy for `seller_applications`, but the authenticated grant shown in that migration is SELECT only. Seller application decisions are intended to use `review_seller_application(...)`, which checks `is_admin()`, locks the pending application, records reviewer/time/note, and updates the seller profile role on approval.

Do not confuse an RLS policy with an SQL privilege: the policy alone does not grant UPDATE. The current migration source therefore does not evidence an authenticated direct-update path for this table.

### 3. Products: authenticated direct writes are not granted in the core migration

The core migration defines seller/Admin INSERT/UPDATE RLS policies, but its explicit authenticated grant for products is SELECT only. Product review is intended to use `review_product_listing(...)`. Service-role column grants appear in the account-lifecycle migration for backend processing. Confirm the full migration chain and effective ACL in isolated staging before treating any direct write as available.

### 4. Account lifecycle requests: broad UPDATE grant, RLS and trigger constrain it

The account-lifecycle migration grants authenticated users SELECT, INSERT, UPDATE on `account_lifecycle_requests`. RLS has:
- owner/admin SELECT;
- owner INSERT for permitted self-service request types;
- Admin INSERT for `admin_status_change`;
- Admin UPDATE;
- owner UPDATE only to cancel their own requested/approved deletion.

A trigger makes request identity, type, reason and requested timestamp immutable. Non-Admin owners are restricted to the cancellation transition and cannot edit Admin decision fields. The Admin review RPC requires an active Admin, a pending request, a valid decision, and a 5–500 character reason; it records reviewer and timestamp and applies the 30-day deletion schedule or reactivation logic.

Because the Admin RLS policy allows all updates to Admins, an Admin can also reach the table directly rather than through the review RPC. The trigger does not generally force Admin updates to follow the RPC's exact transition and audit rules. This is a source-level hardening opportunity: if direct Admin updates are not needed by the UI, revoke authenticated table UPDATE and expose only narrowly scoped RPCs. First confirm that no supported frontend workflow relies on direct Admin table updates.

### 5. Payout requests: no direct authenticated writes

Authenticated users have SELECT only on `seller_payout_requests`. Seller request/cancel and Admin review use dedicated RPCs. The maker-checker migration records approval and payment actors and enforces that the approver and settlement actor differ. The Admin UI currently keeps settlement disabled unless the feature flag is enabled; do not activate it based on source review alone.

### 6. Ledger: read-only for authenticated

Authenticated users have SELECT only on the three ledger tables; the core migration revokes all then grants SELECT. No direct authenticated ledger write is shown. Ledger writes should remain in trusted server-side functions with balanced-entry constraints and explicit backend-only grants.

## Prioritized recommendations — not implemented

| Priority | Area | Safe target design | Required verification |
|---|---|---|---|
| P1 | Admin role changes | Revoke direct authenticated UPDATE of protected profile fields; create a dedicated, reason-required role/capability grant/revoke RPC with actor, target, before/after, reason and timestamp audit | Tests for self-escalation, Admin-to-Admin grants, last-active-Admin safety, stale sessions, unauthorized roles |
| P1 | Account lifecycle | If no Admin UI relies on direct table UPDATE, revoke authenticated UPDATE and keep only self-cancel through a narrow RPC plus Admin review RPC | Search every frontend call site; direct PostgREST UPDATE denial; valid RPC transitions; actor/reason audit |
| P2 | Profile self-service | Replace broad table UPDATE grant with column-level UPDATE on `display_name, phone` for authenticated users; keep role/status changes in separate trusted workflow | Self profile update works; other profile update denied; role/status mutation denied |
| P2 | Seller/product moderation | Keep direct writes unavailable; retain server-side review RPCs and test table ACLs as well as RLS | Direct PostgREST INSERT/UPDATE denial; RPC ownership and actor audit |
| P2 | Finance | Keep payout and ledger writes RPC/backend-only; preserve maker-checker and balanced-ledger invariants | Unauthorized direct DML denial; actor-separation runtime tests |

## Important constraints

- Do not implement a role/capability system until the product owner approves its model and permissions.
- Do not grant role management to a generic Admin by default; this is the very privilege under review.
- No current evidence here establishes hosted database grants, policies, or trigger definitions.
- No Takiya Win resources are involved.
- No production, hosted staging, or live user data was changed.

## Next safe gate

Before making even a draft SQL change, map all current frontend calls that update profiles or account lifecycle requests. Then write disposable-Postgres negative tests for direct table UPDATE attempts and positive tests for the intended RPC paths. Keep proposed ACL changes separate from main until the product-owner capability decision is approved.
