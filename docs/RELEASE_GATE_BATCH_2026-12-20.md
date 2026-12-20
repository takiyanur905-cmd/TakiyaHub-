# TakiyaHub release-gate batch — 2026-12-20

## Verified in this batch

- GitHub Actions run `50633252607` for commit `ddff8da0aed3c74894bf3d2418c3aad434a66015` completed successfully:
  - `schema-static-check`: success.
  - `frontend-build`: success, including npm build, API build and API smoke test.
- Read-through of `server/src/index.ts` confirms the API validates the bearer token with Supabase `auth.getUser(token)`, derives the actor ID from the verified user, and forwards that same bearer token in the Supabase client's global `Authorization` header.
- The digital-download API route invokes the Staging Edge Function `digital-product-download`; it no longer uses the customer JWT to call the revoked claim RPC or sign Storage URLs directly.
- Staging Edge Function `digital-product-download` is ACTIVE with JWT verification enabled. Its source validates the user token, scopes delivery lookup to the authenticated customer, checks expiry and quota, signs a private object URL for 60 seconds, and finalizes the download through the service-role RPC.
- Staging bucket `digital-deliveries` is private, has a 100 MiB file-size limit, and currently has no MIME-type allowlist.
- Staging Storage policies allow approved sellers to insert files only under their own user-ID folder and allow sellers to read their own delivery objects. Customer direct object reads are blocked.
- Current Staging Supabase Advisor read:
  - Critical security findings: 0.
  - Performance warnings: 0.
  - Health warnings: 0.
  - Security linter still reports 30 authenticated-callable SECURITY DEFINER functions. These are intentionally used by role-gated workflows; keep the warning tracked and require signed-JWT role tests before release.

## Remaining blockers — not marked complete

1. **Digital file upload UI/flow:** PR #1 `src/main.tsx` contains no Storage upload call, no digital-delivery file picker, and no upload workflow. The seller API route only registers an already-uploaded object path. Implement and test a seller upload flow, including file type/size rules, before calling digital-product delivery complete.
2. **Real authenticated tests:** No customer, second customer, seller, or admin JWT test credentials were available. The credential-dependent API tests are explicitly skipped when tokens are absent. Build/smoke success is not authorization proof.
3. **Browser lifecycle:** Signup, email verification, password recovery, profile update, login/logout and role-specific navigation still need real-browser tests against Staging.
4. **Marketplace workflow tests:** Customer checkout, seller fulfilment, affiliate attribution, moderation, campaign payment evidence, refunds, payout concurrency and ledger reconciliation still need signed-JWT and two-account tests.
5. **Payment/payout provider:** No provider is selected or configured. Do not accept funds or mark seller payouts paid until provider fees, settlement, webhook signature verification and payout support are reviewed and explicitly approved by the owner.
6. **Production compatibility:** PR #1 remains Draft and unmerged. It is currently diverged from `main` (186 commits ahead, 202 behind; compare status `diverged`) and GitHub reports it as not mergeable. Its 19-migration schema generation conflicts with main's marketplace schema and the current Production project. Do not merge, cherry-pick the migrations, or deploy this PR as-is.

## Environment safety

- This batch made no Production database changes.
- No paid services, billing, payment or payout actions were initiated.
- Staging remains the isolated test environment.
- PR #1 remains open, Draft and unmerged.

## Release decision

**Not release-ready for marketplace transactions.** The CI/build batch and source-level authentication/download checks are complete. Real-user authorization, seller upload UI, browser journeys, financial-provider integration and Production schema/frontend reconciliation remain open. No overall completion percentage is claimed.
