# TakiyaHub release status — 2026-12-21

## Current release state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Release PR: #4, base `main`, head `fix/seller-payable-net-earnings`.
- PR remains Draft/Open; it is not merged or deployed.
- Canonical Supabase project: TakiyaHub (`botosranvfrifjfudbtc`). Staging (`gfayftyjrbpxnajxtcve`) is a separate schema generation and is not a source for Main migrations.
- No Live migration, RLS/grant, user creation, payment, refund, payout, provider connection, email, or paid service was initiated during this batch.

## Owner-approved accounting contract

- Initial Marketplace commission: **0%**.
- Under the current order contract (BDT captured amount equals item subtotal, with no separate tax/shipping/discount/fee fields), total Seller NET equals captured gross.
- Marketplace commission income = 0; retained residual = 0.
- Multi-seller Seller NET is allocated proportionally by seller gross line value; leftover paisa uses deterministic Largest Remainder with seller UUID tie-break.
- Seller NET is seller payable, never Marketplace revenue.
- Partial refunds reverse Seller NET proportionally using cumulative targets and incremental deltas. Multi-seller cumulative refund targets also use Largest Remainder so per-seller reversals sum exactly to refund gross.
- Seller debt created after a prior payout is offset by future Seller NET before another payout can be requested.
- Any change to commission rate/formula requires fresh owner approval.
- Owner-approved refund eligibility: digital product requests within 7 calendar days only if not downloaded; service requests before delivery; after download/completion, documented complaint plus special Admin review (not automatic approval).

## Branch-only implementation added in this batch

1. Fixed the stale zero-commission payment test assertion. CI runs #829 and #830 subsequently passed all six jobs on commit `8efccfcb`; this was before the new refund lifecycle and its tests were added.
2. Added Main-schema refund draft `supabase/ops/drafts/main_schema_refund_lifecycle_2026-12-21.sql`:
   - customer-owned refund request and reservation;
   - admin approval and different-admin completion;
   - payment-row locking and cumulative refund cap;
   - per-seller Largest Remainder cumulative targets and incremental Seller NET adjustments;
   - balanced refund journals, provider-reference uniqueness and audit events;
   - seller debt recovery through future Seller NET;
   - full refund changes order/payment state; completed-order eligibility and entitlement decisions remain blocked/open.
3. Added disposable Main-schema refund runtime tests for multi-seller partial/full refunds, payout debt, future NET offset, maker-checker, idempotency, journal balance, cross-customer RLS and state transitions.
4. Added a separate concurrent Main-schema refund completion fixture and race script. It verifies two concurrent, non-overlapping refund completions serialize against the same payment.
5. Added branch-only product Storage MIME allowlist draft and PostgreSQL metadata/bucket tests. The product bucket remains private and 50 MiB; the branch draft restricts MIME types and rejects generic binary/HTML metadata.
6. Added Main-schema adversarial JWT/RLS/RPC tests for customer ownership, profile role escalation, seller scoping, inactive seller rejection, admin-only RPCs and private payment visibility.
7. Updated the live schema inventory and SECURITY DEFINER review with fresh read-only catalog/Advisor findings.
8. Added Playwright desktop/mobile browser smoke coverage. It stubs Supabase Auth and verifies app boot, catalog state, account navigation, signup invocation and horizontal overflow; it does not claim real hosted Auth/email or deployed-domain verification.
9. Added an independent security/accounting review pack with required scope, evidence and reviewer sign-off; this is prepared for an external reviewer and is not itself an independent review.
10. Corrected stale README/payment integration documentation to match the approved 0% commission/Seller NET policy and added public Bangladesh gateway fee/onboarding screening.

All refund and Storage SQL drafts are under `supabase/ops/drafts/`, not `supabase/migrations/`. They are not applied to either Supabase project.

## Fresh live inventory — read-only

- 14 public Marketplace tables exist; all 14 have RLS enabled; zero public tables without RLS.
- Live migration history includes Marketplace migrations 001–012. Migration 013 is not applied.
- Auth users: 0; orders: 0; payment records: 0; ledger transactions: 0; ledger entries: 0; payout requests: 0.
- Both Marketplace Storage buckets are private. Seller evidence allows PDF/JPEG/PNG with a 10 MiB limit. Product files have a 50 MiB limit but the live `allowed_mime_types` value is NULL. Both buckets currently contain zero objects.
- Supabase Security Advisor reports 14 authenticated-callable SECURITY DEFINER functions; source/ACL review found no anon EXECUTE grant on the reviewed Marketplace RPCs. Do not revoke authenticated grants wholesale.
- Performance Advisor reports 17 foreign keys without covering indexes; review query patterns before adding indexes.
- The frontend repository config contains the public Supabase URL and publishable key, not a service-role key. No verified public TakiyaHub deployment URL/Render service has been established.
- No payment/refund provider is connected. Payout settlement records an externally completed transfer; it does not send money. Frontend payout settlement and digital file transfer remain fail-closed.

## CI status

- Expanded browser smoke on the current head exposed a test assertion bug: successful password recovery intentionally hides `#recoveryPanel`, while the test incorrectly waited for its success paragraph to be visible. The assertion was corrected to verify the panel becomes hidden after `updateUser`; this is a test correction, not a change to Auth behavior. Re-run CI on the new commit before treating browser smoke as passed.

- CI #886 completed successfully with all six then-existing jobs green on code commit `89044f2e`, including Main-schema refund lifecycle, seller-debt recovery, fractional concurrent multi-seller refund, RLS/RPC and Storage MIME metadata tests.
- A seventh `browser-smoke` job was added using Playwright on desktop and mobile viewports. The first run failed before test execution because GitHub's `ubuntu-latest` runner had moved to Ubuntu 26.04, unsupported by the pinned Playwright version. The workflow was corrected to `ubuntu-24.04`.
- Earlier CI run #908 passed all seven jobs on its then-current head; it does not validate the latest changes.
- CI run #918 on the expanded browser-smoke commit failed only in `browser-smoke`: the application correctly hides the recovery panel after successful `updateUser`, but the test incorrectly waited for hidden success text to be visible. The assertion has been corrected to expect the panel to become hidden.
- Latest documented branch commit is `3cfcf6b3f1b2d75bb3f63d8854314c2e53f06b2a`. CI run #923 has been queued on this commit; its seven jobs must finish before the current branch can be called green.
- The prior CI #905 passed six jobs but Browser Smoke failed because the test selected a hidden mobile navigation link. The selector was corrected to target the visible header primary account link; CI #908 then passed.
- The browser smoke uses a mocked Supabase client and local static server. It now exercises signup, login and password-reset initiation on desktop and mobile, including checking the recovery redirect points back to the app origin. It remains frontend regression coverage, not real hosted Auth/email/session recovery, Storage API or deployed-domain testing.
- Fresh read-only Live inventory: Marketplace migrations 001–012 are applied; 14 Marketplace public tables all have RLS enabled; both Storage buckets are private. Seller evidence bucket is limited to PDF/JPEG/PNG at 10 MiB. Product-file bucket is private at 50 MiB but its Live `allowed_mime_types` remains NULL; digital-file upload/download stays disabled in the frontend.
- Fresh read-only function ACL check: 14 authenticated-callable `SECURITY DEFINER` functions are reported by Supabase Security Advisor; none of the reviewed public functions grants EXECUTE to `anon`, all inspected functions have an empty fixed `search_path`, and internal trigger/payment-ledger functions are not callable by `authenticated`. The authenticated-callable RPCs still require external independent review and adversarial JWT tests; do not blanket-revoke them because the app intentionally calls protected RPCs.
- Supabase Advisor warning `authenticated_security_definer_function_executable` is therefore a review item, not proof of an exploit by itself. Each callable function must retain explicit identity, role, ownership and state checks; external reviewer must confirm.

## Remaining release blockers

1. Complete CI run #923 on the latest branch commit. It includes all seven jobs and the corrected password-recovery browser assertion; do not treat it as passed until every job completes successfully.
2. Run real hosted Auth/JWT and email-confirmation/password-recovery journeys with authorized customer, seller, inactive seller and admin A/B test identities. Live Auth user count is zero; do not create users without separate owner approval.
3. Run real hosted Storage upload/download, cross-seller denial, MIME/content-signature rejection, size limits and signed URL expiry. Live product bucket MIME allowlist is currently NULL and no test objects exist; the branch draft must be reviewed and separately approved before Live changes.
4. Verify deployed desktop/mobile routes, direct refresh, signup/login/logout/recovery, seller onboarding, product moderation and order journeys. The new local Playwright test does not replace this; no verified public deployment URL is established.
5. Obtain written provider confirmation for marketplace/submerchant model, digital goods, per-seller settlement, refund API/webhooks and exact fees. SSLCOMMERZ public terms restrict resale/subcontracting; aamarPay and shurjoPay require further marketplace-specific confirmation. No provider is selected or connected.
6. Obtain an external independent security and accounting reviewer to complete `docs/INDEPENDENT_SECURITY_REVIEW_PACK_2026-12-21.md`. The pack is prepared, but independent review has not been performed.
7. Implement and test the owner-approved 7-day/no-download digital eligibility, not-yet-delivered service eligibility, and complaint/special-Admin-review path after download or service completion.
8. Present exact migration, backup/rollback plan, expected impact and request separate approval before applying migration 013, Refund SQL, Storage policy changes, provider setup, Auth user creation or any other Live changes.

## Release decision

**NOT RELEASED — not 100% complete.** Keep PR #4 Draft/Open. Do not accept live customer funds or enable refund, payout settlement or digital file transfer until all applicable gates pass and the owner separately approves Live rollout.
