# Admin Role Model Decision Note (2026-12-22)

## Status and safety boundary

**Decision required; no authorization policy is changed by this note.** This document is a design checkpoint for the Marketplace schema in GitHub `main`. It does not describe a deployed migration and does not authorize live database changes.

The live TakiyaHub-Staging project is a different schema generation. Its historical `user_roles` model and role names must not be treated as if they already exist in the main schema.

## Evidence from the current repository contract

- Main schema migrations define a single `admin` account role alongside `customer` and `seller`.
- Main admin RPCs use the shared `is_admin()` authorization helper.
- Main runtime tests prove that an ordinary customer and seller are denied selected admin operations, and that revoking the database-side admin role invalidates a stale JWT for tested operations.
- These tests do **not** establish least-privilege separation between finance, support, content moderation, seller onboarding, and platform administration.
- The historical Staging review documented separate roles including `super_admin`, `finance_admin`, `support_admin`, `content_admin`, `seller_admin`, and `analyst`. That is evidence of a different existing model, not automatic approval to copy it into main.

## Why the decision matters

A generic `admin` role makes every RPC guarded only by `is_admin()` available to every account holding that role. This can grant support or content operators access to payment, refund, payout, user-role, and other high-impact operations. Conversely, changing role checks without a complete inventory can accidentally lock out legitimate workflows or leave frontend actions failing.

## Options for product-owner decision

### Option A — Keep one generic admin role

- Smallest schema and UI change.
- All admins remain trusted for all admin RPCs.
- Requires explicit acceptance that admin accounts are highly privileged and tightly controlled.
- Does not meet a least-privilege separation objective.

### Option B — Add named operational roles

Candidate roles to evaluate (not approved): `super_admin`, `finance_admin`, `support_admin`, `content_admin`, `seller_admin`, and `analyst`.

- Finance actions (payment review, refund approval/completion, payout approval/settlement) can be restricted to finance-authorized roles.
- Support, content, and seller-onboarding access can be separated.
- Requires a documented role-to-RPC matrix, migration of existing admin assignments, frontend navigation/visibility changes, and tests for both allowed and denied paths.
- Must define whether roles are mutually exclusive or combinable, who may grant/revoke each role, and how emergency access is audited.

### Option C — Capability/permission model

- Assign permissions such as `payments.review`, `refunds.complete`, `payouts.settle`, `users.support`, and `products.moderate` to roles or individual operators.
- Most flexible, but adds policy and operational complexity.
- Requires careful server-side permission checks; hiding UI controls is never sufficient.

## Recommended engineering direction (not a policy decision)

Prefer a server-enforced least-privilege model equivalent to Option B as the initial target, with a capability matrix documented before implementation. Keep `super_admin` as the only role allowed to grant or revoke privileged roles. Do not equate a generic `admin` claim in a JWT with financial authorization. The final role names and exact permissions require product-owner approval.

## Required RPC inventory before implementation

For every public SECURITY DEFINER function and every admin-facing Edge Function, record:

1. Exact signature and caller (frontend, Edge Function, trusted backend, trigger).
2. Required role/permission and active-account requirement.
3. Whether the function reads or mutates personal, seller, payment, refund, payout, ledger, or storage data.
4. Ownership/tenant checks for every user-supplied identifier.
5. Whether a distinct actor is required (maker-checker).
6. Idempotency, locking, and state-transition constraints.
7. Positive and negative JWT tests, including anonymous, customer, seller, inactive account, wrong admin role, correct role, and revoked role.

## Release gate

Do not change the main role enum, role tables, `is_admin()`, RPC grants, RLS policies, or frontend role gates until:

- the product owner selects the role model and approves the exact role/permission matrix;
- all admin RPCs and frontend callers are inventoried;
- migration/backfill and rollback strategy is reviewed;
- disposable PostgreSQL tests cover each allowed and denied role path;
- stale-token revocation and role-change behavior are tested;
- no live Staging or production project is modified without separate explicit approval.

## Explicitly not done

No schema, data, grant, RLS, function, frontend, Auth, or production change was made. No roles were assigned, revoked, or inferred. No live project was accessed or modified as part of this design note.
