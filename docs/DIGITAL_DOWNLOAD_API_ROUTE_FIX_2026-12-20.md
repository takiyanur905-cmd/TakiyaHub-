# Digital Download API Route Correction — 2026-12-20

## Finding
A read-through of the PR branch server API found a legacy customer download route that still called `claim_digital_product_download` and then attempted to create a signed Storage URL directly with the customer's anon/JWT client. Staging hardening had intentionally revoked customer execution of that claim RPC and restricted customer direct Storage reads. That old route therefore no longer matched the hardened download architecture and would fail for API users.

## Change made
- Updated `server/src/index.ts` on PR #1 branch `foundation/core-platform`.
- The route now invokes the trusted `digital-product-download` Edge Function using the authenticated Supabase client and passes only `delivery_id`.
- It returns the signed URL and expiry from the Edge Function response.
- It no longer calls the revoked claim RPC or signs a Storage URL in the API process.
- Commit: `ddff8da0aed3c74894bf3d2418c3aad434a66015`.

## Verification
- Read back the PR branch file after commit: the legacy claim-RPC route is absent and the Edge Function invocation is present.
- GitHub Actions run 330 (`50633252607`) was triggered for the change. At the time of this report, `frontend-build` was running npm install and `schema-static-check` was queued; final result pending.
- No authenticated runtime request or signed download was executed because Staging has no Auth test users or delivery fixtures.
- Staging and Production databases were not changed by this code correction. PR remains Draft/unmerged. No secrets, paid services, or new external access grants were added.
