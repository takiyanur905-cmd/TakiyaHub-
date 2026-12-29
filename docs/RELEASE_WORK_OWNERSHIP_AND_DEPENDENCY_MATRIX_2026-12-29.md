# Release Work Ownership and Dependency Matrix — 29 December 2026

## Purpose

This matrix reconciles the existing AdSense/Affiliate Release Checklist and Final Release Blocker Register. It assigns the remaining work to the party who can actually complete it and prevents repeated source audits. It is an internal planning artifact, not a release approval.

**Current gate: NOT READY TO PUBLISH OR MONETIZE.** PR #159 remains a draft candidate. No revenue, live deployment, AdSense approval, or affiliate approval is established.

## Work ownership

| Blockers | Owner | What can happen next | Dependency / closure evidence |
|---|---|---|---|
| B01–B02 | Owner (private checks) | Privately verify the current registration/legal form; verify and approve the public contact channels and what details may be published. | Private record check and explicit public-use decision. Do not put identity documents or private identifiers in GitHub. |
| B03 | Owner + qualified Bangladesh counsel | Give counsel the prepared review brief and obtain written advice on contracting party, consumer/seller obligations, jurisdiction, complaints, privacy rights, children and retention. | Counsel's written outcomes; no legal conclusion may be inferred from the brief. |
| B04 | Owner + counsel | Review and approve the proposed off-login privacy/complaint workflow; designate a monitored contact and responsible reviewer. | Approved workflow, response/escalation targets and later signed-out delivery test. |
| B05 | Owner | Confirm whether to publish the separate static public site, confirm hostname availability and explicitly authorize publication. | Owner decision and verified hostname. Proposed Cloudflare slug/hostname is not reserved. |
| B06–B07, B09 | Owner + relevant providers | Complete the single combined private provider review already specified in the B06–B10 evidence plan. | Actual Supabase, email, hosting, DNS/CDN/logging, backup, subprocessor/location and retention facts. Do not infer production settings from source or attempted SMTP configuration. |
| B08 | Owner/reviewer | Wait until an approved staging/public target exists; then perform the one planned browser storage/network inspection. | Redacted browser evidence from the actual target. Not actionable against a nonexistent deployment. |
| B10 | Owner/reviewer | Perform the planned controlled seller-document authorization review using non-real test data. | Production role, private bucket and signed-link evidence. Do not use real seller/customer documents in shared evidence. |
| B11 | Maintainer, with owner/counsel approval | Update Privacy/Terms only after B01–B10 facts and legal outcomes are available. | Text must match verified production data flows and approved legal wording. No speculative retention, processor, jurisdiction or service promises. |
| B12 | Maintainer | Add canonical URLs and sitemap only after B05 hostname is verified. | Exact confirmed public hostname; then hostname-specific crawler checks. |
| B13 | Owner authorizes; maintainer executes | Deploy only the separate static package after explicit publication approval. | Confirmed project/hostname, fresh approved package and explicit deployment authorization. Never deploy the Marketplace app as the public root. |
| B14 | Reviewer | Run the single planned live release test after B13. | Actual deployed hostname; test report covering public URLs, mobile/desktop, links, robots/sitemap, signed-out access, Marketplace login boundary and console/network errors. |
| B15 | Maintainer | **Source pin completed:** Marketplace `index.html` now uses `@supabase/supabase-js@2.121.0` instead of floating major `@2`. The existing public-content CI check passed on the code commit (run #115); a focused browser/runtime compatibility test remains outstanding. | Exact version decision and source read-back are complete; keep B15 open until runtime compatibility is checked in an authorized environment. This does not authorize deployment. |
| B16 | Owner | Personally complete Google account/site eligibility and application steps only after public release gates are met. | Google account/site verification and Google's actual review outcome. Approval is not guaranteed. |
| B17 | Owner approves exact values; maintainer implements | Add the exact Google-issued publisher ID/snippet and ads.txt only after separate explicit approval. | Exact publisher details and explicit implementation approval. Never fabricate IDs. |
| B18 | Owner | Choose a program, review current terms and personally accept them. | Owner's acceptance and program approval. |
| B19 | Owner approves links; maintainer implements | Add only approved affiliate links, nearby disclosure and required privacy/consent changes. | Accepted program terms, approved URLs, verified tracking/consent disclosures and owner approval. |
| B20 | Owner/reviewer | Test affiliate destinations, disclosure, attribution and payout eligibility after activation is authorized. | Dated evidence using approved links and program rules. |

## Maintainer-only work versus gated work

### Can be prepared by the maintainer without new external access

1. Inspect and, if still applicable, pin the Supabase JS CDN dependency (B15), keeping the change minimal and source-level.
2. Prepare hostname-independent documentation and release instructions.
3. After owner/provider/counsel evidence arrives, make only the corresponding policy and metadata changes (B11–B12).
4. After explicit authorization, package/deploy and perform the single live test (B13–B14).

### Must not be represented as maintainer-completable

- Legal identity, contact-channel control, legal advice, privacy-request staffing, provider configuration, actual retention, production browser behavior and seller-document permissions (B01–B10).
- Google account/site approval and publisher identity, affiliate agreement acceptance, publisher IDs and permission to publish (B16–B19).
- Live attribution/payout verification before an approved program is active (B20).

## Non-duplication rule

Reuse the existing source audits, Contact/About audit, policy accuracy audit, deployment-path audit, source-copy parity audit, counsel brief, Cloudflare Direct Upload runbook and B06–B10 evidence plan. Do not repeat those checks unless the relevant source/configuration changes or a specific defect is identified. The one live release test (B14) is reserved for after deployment; it is not a substitute for the existing source-level checks.

## Next executable sequence

1. No new provider login, account connection or permission grant is needed for this planning step.
2. The B15 source change is now made: the Marketplace CDN URL is pinned to the reviewed exact version `2.121.0`. The remaining B15 item is a focused runtime compatibility check when an authorized test environment is available.
3. In parallel, the owner-controlled B01–B05 decisions and provider evidence B06–B10 remain the critical path. No policy finalization, publication, merge or monetization should be inferred until the applicable gates are met.

**Status remains: preparation only — not release-cleared, not published, not monetized, and no revenue claimed.**


## CI evidence reconciliation — 29 December 2026

The exact workflow definitions and commit-run lookups were checked to avoid treating test definitions as passing evidence.

- Public-content check run #115 (ID `52455119448`) passed on code commit `ba7286a10c803b7f8f2a909076514c16c490b545`. Current PR head `cd47752123f1e2d0e87bb42c90f01963d32325cf` has no separate run returned for either push or pull_request; later commits are documentation-only, so reuse run #115 for unchanged public-content code rather than rerunning it.
- The public-content workflow runs only `scripts/check-public-content-pages.js`; it does not run the broad quality/database/browser suites.
- `quality.yml` has a manual `workflow_dispatch` trigger and a pull_request trigger for PRs targeting `main`; its push allowlist excludes this feature branch. No successful quality-workflow run is established by the checked commit-run evidence. Do not infer tests passed from the workflow file.
- `package-public-site.yml` can be manually dispatched and packages/validates the exact 16-file Cloudflare static site into a temporary ZIP; it does not deploy. No current-HEAD run is evidenced.
- B08/B10/B14 and the focused B15 runtime check remain environment/owner-gated.

No workflow was dispatched or rerun. No deployment, merge, provider access or production change occurred.


## CI evidence update — 29 December 2026

The synchronized release-branch commit `35bb56e28c62e77a62227f07c3eacf59850f9e28` was tested by Quality Checks run #3866 (ID `52462013238`, push event). The run completed successfully: all 10 jobs passed, including the disposable full-schema PostgreSQL release gate, RLS/SECURITY DEFINER authorization matrix, payout/refund concurrency tests, digital-delivery fail-closed checks, desktop/mobile browser smoke and Product Storage API integration against an isolated local Supabase stack. This updates the older CI evidence notes above; those historical run numbers and older commit references remain historical, not current-head status.

The CI result does not close owner/provider/counsel blockers, does not prove production runtime behavior, and does not authorize merge, Cloudflare deployment, DNS changes or monetization. PR #159 remains open, Draft and unmerged. Avoid repeating the passing suite without a relevant code change or a specific defect.


## CI follow-up — 29 December 2026

Run #3867 showed that the Storage integration job failed before the CLI was installed because `version: latest` resolution hit the GitHub Releases API rate limit; the later `supabase stop` command then failed secondarily because the binary was absent. The workflow now pins Supabase CLI `2.122.1` on the supported v2 line for this repository's `config.toml` local stack and guards cleanup when the CLI is unavailable. This is a CI dependency-resolution recovery, not a change to production Supabase. A fresh exact-commit run must pass before treating Storage integration as verified. Other jobs in run #3867 were not all complete at the time of this update.


## B15 dependency status correction — 29 December 2026

Any earlier row or note describing the pinned Supabase JS CDN runtime compatibility test as pending is superseded: **B15 is closed for source-level CDN runtime compatibility**. The test used the actual pinned CDN bundle in Playwright Chromium with dummy project values and did not contact a real Supabase project. See [`B15_RUNTIME_CHECK_CLOSURE_2026-12-29.md`](B15_RUNTIME_CHECK_CLOSURE_2026-12-29.md) for exact-head CI evidence and limitations. Production Supabase auth/data/Storage evidence remains separate and outstanding where listed in the other blockers. This correction does not authorize merge, deployment, or Production changes.


## Superseding current-state reconciliation — 29 December 2026

- B15 is CLOSED for source-level Supabase JS CDN runtime compatibility only. The pinned 2.121.0 bundle loaded in Playwright Chromium using dummy project values; no real Supabase project was contacted. Production Supabase auth/data/Storage readiness remains separate.
- B03 referral email to chandpurdistrictbarassociation@gmail.com was sent but Gmail returned 550 Address not found; it was not delivered. The owner-authorized Association contact form was not submitted; no phone call, lawyer engagement, consultation or legal opinion exists. This supersedes any earlier wording that says delivery is unconfirmed or a response is pending.
- B01 owner evidence: owner reports QR/online verification, current validity and sole-proprietorship form for সরকার এন্টার প্রাইজ. This is not independent registry verification; counsel must still approve contracting-party wording.
- B02 owner decision: existing public email and phone are approved and owner-monitored; signed-out delivery/response testing remains outstanding.
- B04 remains owner-only coverage by decision, with a 3-business-day initial acknowledgement target only. Signed-out delivery, case logging, urgent escalation, proportionate verification, retention and counsel review remain open.
- B05 proposed Cloudflare Pages name/slug/hostname is selected, but availability is not checked/reserved and publication is not authorized.
- B21 source now includes primary-source references, labelled hypothetical examples, owner-approved brand-level attribution and contextual article links. Public Monetization Content Checks passed on exact snapshot 6e8ac3f51c9d8e56c00ceb90eb292049c6fc4969. B21 remains OPEN for human editorial review and post-publication external-destination review.
- At exact HEAD 41056a92e06b473069effdcaf8fedd7907f1d0c9, Package Cloudflare Public Site, Public Monetization Content Checks and Combined delivery/refund runtime gate succeeded. TakiyaHub Quality Checks was still in progress at last lookup; do not claim its exact-HEAD suite passed until completion. The previous snapshot 6e8ac3f... had all four workflows successful, including all 10 Quality Checks jobs and disposable Storage HTTP API integration.
- PR #159 remains Draft, Open and Unmerged. No merge, deployment, DNS change, Production configuration change, external account connection, monetization activation, checkout/payment, seller upload or buyer download occurred. No revenue or external AdSense/affiliate approval is established.

This reconciliation supersedes older conflicting status statements above; historical entries are retained as an audit trail. No owner, counsel, provider, hosting or publication gate is closed by this documentation update.
