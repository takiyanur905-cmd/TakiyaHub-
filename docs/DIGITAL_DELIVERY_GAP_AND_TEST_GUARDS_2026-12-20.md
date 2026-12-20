# TakiyaHub — Digital Delivery Gap & Release Blockers
Date: 2026-12-20

## Verified on isolated Staging
- Project: TakiyaHub-Staging (`gfayftyjrbpxnajxtcve`).
- `digital-product-download` Edge Function is ACTIVE, version 1, with JWT verification enabled.
- `digital_product_deliveries` has customer/seller participant SELECT policy; direct anon access is revoked and authenticated write privileges are restricted.
- `digital_products` INSERT/UPDATE policies require the authenticated seller to be approved and to own the row.
- Private `digital-deliveries` Storage INSERT policy requires the first object path segment to equal the authenticated seller UUID and requires an approved seller profile.
- Seller Storage SELECT is scoped to the seller's own delivery records. Customer direct Storage SELECT is intentionally absent; customer downloads go through the signed-download Edge Function.
- Staging currently has zero Auth users. No signed-JWT seller/customer/admin runtime tests have been performed.

## Confirmed implementation gap
The PR branch server exposes `POST /api/v1/seller/digital-deliveries`, which creates a delivery record after a file object has already been uploaded. The frontend has customer secure-download UI, but the current `src/main.tsx` has no digital-product seller file-upload form or complete product-creation/upload flow. Therefore seller digital upload is not complete and must not be described as complete.

## Test reporting correction
Commit `9ce899363909f999f072998dc253849ace0f76ce` changes two remaining credential-dependent API tests from silent early-return checks to Vitest `skipIf(!userToken)` checks. This ensures absent credentials are represented as skipped rather than passing tests. This commit is on `foundation/core-platform`; CI for this exact commit has not yet been observed.

## Release blockers
1. No staging Auth test users or signed access tokens are available; authenticated customer/seller/admin workflows remain unverified.
2. Seller digital product creation and private file upload UI/API orchestration is incomplete.
3. Product discovery/purchase and the end-to-end paid-order-to-delivery workflow require authenticated integration tests.
4. Payment provider and seller payout provider have not been selected or approved; no payment/payout automation is configured.
5. PR #1 remains open and unmerged. Production schema and frontend are not compatible with a blind merge/deploy; a separate migration and frontend cutover plan is required.
6. The Staging security advisor reports 30 authenticated-callable SECURITY DEFINER routines. Their source and role gates were reviewed, but signed-JWT positive/negative authorization tests are still required. Four internal ledger/role tables have RLS enabled without policies and no direct anon/authenticated table grants; the no-policy linter findings are informational in this design.

## Scope and safety
No Production database or frontend was changed. No paid services, billing, provider accounts, or external access grants were added. Staging remains isolated.
