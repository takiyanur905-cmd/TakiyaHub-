# Staging SECURITY DEFINER Function Grant Review — 2026-12-21

## Scope and safety
Read-only inspection of Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`) on 2026-12-21. No database writes, grants, migrations, or settings were changed. This is a point-in-time review, not a penetration test or release approval.

## Grant inventory
Supabase Security Advisor reports 32 public-schema SECURITY DEFINER functions executable by `authenticated`. A direct catalog query confirmed for the 32 reviewed functions:
- `authenticated` EXECUTE: true
- `anon` EXECUTE: false
- `PUBLIC` EXECUTE: false
- All inspected functions have a function-level `search_path` configuration (empty search_path; several also explicitly include `pg_temp`).

Therefore the 32 warnings do not indicate anonymous or PUBLIC execution. They identify elevated functions callable by signed-in users; each function still needs authorization and data-scope review.

## Preliminary classification
- 18 admin/role-oriented functions: source contains role-check helper references. This is a positive source-level indicator only; runtime JWT tests remain required.
- 13 user/seller/customer functions: source contains `auth.uid()` checks. Ownership, tenant isolation, and parameter validation still require function-by-function testing.
- 1 published digital product listing function: authenticated execution is granted and the function returns published catalog fields. Confirm this is the intended visibility model before enabling digital products.

## High-priority finance findings
1. `admin_review_payment` requires a finance-admin role, locks the payment/order, checks evidence and amount, and records approval. It creates a commission row, but the inspected function does not post a balanced seller-payable recognition journal. The staging ledger lifecycle is therefore incomplete.
2. `admin_review_payout` checks finance-admin role and records review/proof, but the live definition has no distinct approver-versus-settler actor guard and no settlement journal posting. Do not treat it as a completed payout integration.
3. `admin_review_refund` checks finance-admin role and prevents requester self-approval. The inspected completion function still requires independent maker-checker validation; a disposable-database draft/test exists, but has not been applied to live Staging.
4. `request_refund` uses an idempotency lock, verifies payment ownership/status, and caps requested refunds against the remaining payment amount. This request-side cap is a positive control; provider completion and cumulative commission reversal must also be tested.
5. The existing live `admin_complete_refund` has a partial-refund cumulative commission delta defect documented separately. The correction remains draft-only pending repeatable fixture tests and owner approval.

## Release restrictions
- Do not apply drafts or alter live grants as part of this review.
- Keep payout settlement and digital file transfer disabled.
- Do not create or execute real payment, payout, or refund transactions.
- Before production release: run real Supabase JWT/RLS tests for customer, seller, finance admin, super admin, and anonymous roles; verify object-level access; validate balanced seller-payable, payout, and refund journals; and obtain explicit approval for the canonical database and migration plan.

## Evidence boundary
Catalog grants and function definitions were inspected read-only in the named Staging project. Source-text pattern classification is not proof that every branch is secure. No live adversarial JWT/API test was performed.

## Additional RLS, table-grant, and Storage inspection
A read-only catalog query found:
- Public schema tables with RLS disabled: 0 (all inspected public tables had RLS enabled).
- Public schema policies: 77 for authenticated and 1 for anon.
- Table-level grants are broader than the policies: anon has 273 privilege grant rows across 39 public tables; authenticated has 274 grant rows across 40 public tables. The grants include broad SQL privileges, while RLS policies constrain row access. In particular, the anon role has only one public-schema RLS policy (enabled feature catalog). This means the broad grants are currently constrained by RLS, but they are unnecessarily permissive and create a future-regression risk if a permissive policy is added.
- The private `digital-deliveries` Storage bucket is configured as non-public, with a 100 MiB size limit and no MIME allowlist.
- Two Storage policies exist: authenticated approved sellers can upload under their own user-ID folder; sellers can read their own delivery objects. No customer direct-read policy was found, which is consistent with signed, short-lived delivery URLs rather than direct bucket access.
- The bucket currently contains 0 objects at inspection time.

## Additional remediation priority
Before production release, prepare a least-privilege table-grant migration in a disposable clone: revoke broad anon table privileges and grant only the exact minimum needed for intentionally public read surfaces (if any). For authenticated users, grant only required table operations and keep financial/audit tables read-only or RPC-mediated where possible. Re-run all RLS and role matrix tests after the grant change. Do not change live grants based on this report alone.
