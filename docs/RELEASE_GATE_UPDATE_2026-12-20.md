# TakiyaHub Release Gate Update — 2026-12-20

## Latest CI result
- PR #1 head: `44cc5fee29ed9e276824cbd5a1b07efc00655880`
- GitHub Actions run: `50632825680` (run 329)
- `schema-static-check`: SUCCESS
- `frontend-build`: SUCCESS, including `npm run build`, API build and API smoke test.
- Seven credential-dependent API tests now explicitly skip when required tokens are absent. `RELEASE_GATE=true` now requires customer, second-customer and finance-admin access tokens. These tests were not executed because no test tokens/users were provisioned.

## Current Staging state
- Staging project `gfayftyjrbpxnajxtcve` remains ACTIVE_HEALTHY.
- 44 public tables; all 44 have RLS enabled.
- The `digital-product-download` Edge Function is ACTIVE (version 1), with platform JWT verification enabled.
- Read-back of deployed function source confirms it validates the bearer token, scopes delivery lookup to the authenticated customer, checks expiry and current download count, creates a 60-second signed URL from the private bucket, then atomically finalizes the download through a service-role-only RPC before returning the URL.
- No Auth users, delivery rows, or delivery objects exist in Staging. Real JWT, file upload/download, expiry, limit and concurrency tests remain blocked.

## Current advisor findings
- 30 authenticated-executable SECURITY DEFINER function warnings remain. Source review found role/ownership checks in the reviewed functions, but catalog/source inspection is not a substitute for negative tests with real JWTs.
- Four informational RLS-enabled/no-policy findings remain on internal tables: `journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`. Direct API grants were revoked; these tables remain deny-by-default to API roles.
- 56 unused-index INFO findings are expected in an empty staging environment; do not remove indexes without workload/query-plan evidence.
- Performance lint checks previously cleared the auth.uid initplan and duplicate permissive-policy warnings; runtime equivalence still requires JWT tests.

## Admin phone-number scope review
- `admin_list_users` returns phone numbers only to `super_admin` and `support_admin`; `seller_admin` receives NULL in the general user directory.
- `admin_list_seller_applications` returns applicant phone numbers to `super_admin` and `seller_admin`. This is plausibly needed for seller verification, but the product owner must confirm the least-privilege requirement before changing it. No change was made.

## PR / production status
- PR #1 remains OPEN, DRAFT, UNMERGED, and `mergeable=false`; there are no submitted reviews or inline review comments.
- The default branch still has a legacy static frontend that diverges from the PR React/Vite frontend and schema. Do not merge or deploy without a production-compatible migration and frontend cutover plan.
- Production project `botosranvfrifjfudbtc` was not modified.
- No paid service, payment provider, payout integration, new credentials, test identities, or external access grants were added.

## Remaining release gates
1. Provision controlled customer, second-customer, seller and finance-admin test identities through an approved secure route, then run signed-JWT/RLS negative and positive tests.
2. Run authenticated browser tests for sign-up, login, logout, password recovery, profile lifecycle, seller/customer flows and digital delivery.
3. Test seller upload ownership, customer signed download, expiry, download limit and concurrent requests against Staging.
4. Complete independent review and runtime tests for privileged financial/admin RPCs.
5. Confirm seller-admin need for applicant phone numbers and document masking/retention rules.
6. Reconcile main-vs-PR schema/frontend divergence and design a reviewed production migration, rollback and cutover plan.
7. Only after provider fees/capabilities are verified, design payment/webhook and seller payout integrations. No provider is enabled.

CI success is not production readiness. No overall completion percentage is asserted while these release gates remain open.
