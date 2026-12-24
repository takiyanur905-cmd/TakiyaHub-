# Phase 3 Marketplace Security Review & Release Gate

Status: **Draft evidence pack — not an independent approval or release authorization.**

Scope: PR #101 (Marketplace verticals), PR #102 (foreign-key indexes), PR #103 (workflow status guards), PR #104 (submitter history and Admin-reviewed lead erasure), and PR #105 (append-only erasure audit). All SQL runtime evidence must come from disposable PostgreSQL. No canonical/hosted database changes are permitted as part of this review.

## Evidence index

| Area | Evidence | What it demonstrates | Limitation |
|---|---|---|---|
| Marketplace schema and RLS | `supabase/migrations/20261224120000_phase3_marketplace_verticals.sql` | Additive tables, RLS policies, explicit client grants, moderation and consent RPCs | Source review is not an independent approval |
| Marketplace runtime | `supabase/tests/phase3_marketplace_verticals_runtime.sql` | Synthetic customer/seller/admin isolation, consent stamping, moderation, reports, reviews, and account-erasure paths | Disposable fixtures do not prove hosted Auth/provider configuration |
| FK indexes | `supabase/migrations/20261224130000_phase3_foreign_key_indexes.sql` and `supabase/tests/phase3_foreign_key_indexes_runtime.sql` | Three Phase 3 child-side indexes exist and are valid | Does not replace query-plan review on representative production-scale data |
| Workflow status boundary | `supabase/migrations/20261224140000_phase3_workflow_status_guards.sql` | Employer/business-owner status transitions are constrained; submitters can only request erasure of their own lead, with RLS allowing only that request | Runtime regression passed in Run #2827; independent review remains pending |
| Public review column grants | `supabase/migrations/20261224150000_phase3_public_review_column_privileges.sql` | Anonymous visitors can read display-safe review fields but not reviewer UUIDs, moderation identities or internal notes | Verified by Run #2827 |
| Public marketplace listing column grants | `supabase/migrations/20261224160000_phase3_public_listing_column_privileges.sql` | Anonymous visitors receive only display-safe columns for classifieds, business directory and jobs; owner/employer identities and moderation notes remain unavailable | Verified by Run #2827; independent reviewer should confirm frontend query-field completeness |
| Workflow regression coverage | `supabase/tests/phase3_marketplace_verticals_runtime.sql` | Employer cannot withdraw an applicant's application or forge lead erasure; lead submitter cannot mark a lead contacted/qualified; owner cannot forge submitter erasure | Disposable runtime evidence; independent reviewer should inspect fixture identities and RLS assumptions |
| Job/business association guard | `supabase/migrations/20261224180000_phase3_job_business_ownership_guard.sql` and `supabase/tests/phase3_marketplace_verticals_runtime.sql` | Employer cannot attach a draft job to another seller's published business listing; own published business association remains allowed | Verified in Run #2852 on application-code SHA `7330139269e865045f0a8ec3d5121573fcae467a`; independent review remains pending |
| Admin lead erasure completion | `supabase/migrations/20261224190000_phase3_admin_lead_erasure_completion.sql` and `supabase/tests/phase3_marketplace_verticals_runtime.sql` | Admin-only locked completion RPC redacts lead name/email/phone/message and submitter linkage; preserves non-identifying consent timestamp; repeat completion fails closed | Verified in PR #104 Run #2870, all 9 jobs passed; independent review remains pending |
| Exact latest PR #105 head CI | `40b86ecd3c18b480733452dcd62172babe09948b` | [Run #2925](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51552620118), all 9 jobs passed: full-schema disposable PostgreSQL, complete SECURITY DEFINER ACL inventory, Phase 3 privacy/erasure tests, FK indexes, payout/refund concurrency, browser smoke, static checks, and fail-closed Refund/Digital Delivery gates | Disposable CI only; not hosted staging, backup/restore, or independent approval |\n| Append-only lead erasure audit | `supabase/migrations/20261224200000_phase3_business_lead_erasure_audit.sql` and Phase 3 runtime tests | Records the submitter's erasure request and Admin completion actor/time without copying contact PII; audit table is RLS-enabled and inaccessible to browser/service roles | PR #105 security-test head `1d192f34395fac7e42dd52833626f073618ae6ca`: [Run #2916](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51550193926), all 9 jobs passed, including the full anon/authenticated/service_role table-privilege denial matrix; independent review remains pending; follow-up documentation/runbook head `5ac50ace9270f8f742d01dad3db6c1903d86c32c` passed push CI [Run #2923](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51552348969), all 9 jobs passed, including full-schema PostgreSQL, Phase 3 runtime tests, SECURITY DEFINER ACL inventory, browser smoke, and both fail-closed gates. Run #2916 remains the earlier security-test evidence |
| Pending erasure PII lockout | Migration `20261224190000_phase3_admin_lead_erasure_completion.sql` and Phase 3 runtime tests | Immediately after a submitter requests erasure, the business owner can no longer read or update that lead; only submitter and Admin can see the pending request | Verified in PR #104 Run #2870, all 9 jobs passed; independent review remains pending |
| Hosted Storage/Auth harness safety | PR #97: `.github/workflows/hosted-storage-runtime.yml`, `scripts/hosted-storage-runtime.mjs`, `scripts/check-storage-contract.js` | Manual-only workflow, protected GitHub Environment, exact HTTPS project-origin allowlist, known protected refs rejected, fixture IDs/objects tracked before writes, cleanup failures fail CI | All 9 CI jobs passed on latest guarded head `043ad0b031f6b976360794d6a98a287ed0ab118d` — [Run #2877](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51539650391); hosted staging test itself not run |
| PR #104 complete Phase 3 privacy flow | `phase3.js`, `index.html`, `20261224190000_phase3_admin_lead_erasure_completion.sql`, runtime tests and browser smoke | Submitter history/request UI, immediate owner PII lockout, Admin review queue and confirmed redaction completion | All 9 CI jobs passed on head `a94991348ad7cfee9bd8be20871be909e11835d8` — [Run #2870](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51538625002); hosted Auth remains unverified |
| PR #101 CI | [Run #2786](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51527956157) | Required CI passed for head `76d2958a03b40a256a078c808d240599c349912c` | PR remains Draft and unmerged |
| PR #102 CI | [Run #2788](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51528003402) | Required CI passed for head `db3d382b136b5177318e3fcf67cf7f28d7019ec3` | PR remains Draft and unmerged |
| PR #103 CI | [Run #2852](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51533237363) | All 9 jobs passed on application-code commit `7330139269e865045f0a8ec3d5121573fcae467a`, including the Phase 3 cross-seller job/business association guard and runtime regression | Current PR head may include a later documentation-only evidence update; browser smoke uses mocked Supabase Auth and is not hosted Auth/provider verification |
| Prior regression result | [Run #2798](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51529101636) | Exposed that the submitter erasure path was blocked by RLS; the follow-up migration adds the narrow submitter-only erasure policy and stronger error-specific tests | Historical failed run; corrected implementation passed in Run #2827 |
| Earlier full-schema baseline | [Run #2794](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51528708519) | Full-schema disposable PostgreSQL, migration gates, browser smoke and static checks passed before the final submitter-specific guard refinement | Historical baseline; Run #2827 is the later evidence |

## Independent reviewer checklist

An independent reviewer who did not implement these changes should record reviewer identity, date, commit SHA, findings, and explicit pass/fail for each item.

- [ ] Review the complete diff of PR #101 against its actual base, including every SQL policy, grant, trigger, RPC and frontend call site.
- [ ] Verify migration `20261224160000_phase3_public_listing_column_privileges.sql` exposes all fields used by anonymous catalog queries while withholding `owner_id`, `employer_id` and `moderation_note`.
- [ ] Confirm every new table has RLS enabled and that anon/authenticated table privileges match the intended access matrix.
- [ ] Confirm public reads expose only approved/published records and never private lead/application/report data; anonymous service-review access must exclude reviewer IDs, moderation IDs and internal notes.
- [ ] Confirm seller/employer ownership checks cannot be bypassed by changing owner IDs, business IDs, job IDs or status values, including attaching a job to another seller's published business listing.
- [ ] Confirm the lead submitter can only request erasure of their own lead; the business owner can only update operational lead states; neither can impersonate the other.
- [ ] Confirm applicants cannot read another applicant's application and employers can read only applications for their own jobs.
- [ ] Confirm consent text and timestamps are server-validated/stamped and cannot be rewritten by clients.
- [ ] Review every SECURITY DEFINER function for fixed search_path, explicit authorization, null handling, least-privilege EXECUTE grants, and safe row locking where needed.
- [ ] Confirm report submission rejects self-reporting and unavailable targets; moderation decisions are audited and cannot be replayed on already-resolved reports.
- [ ] Confirm service reviews require the authenticated customer, completed order, verified payment, completed delivery, and no applicable refund; verify duplicate review prevention.
- [ ] Confirm profile deletion invokes the anonymization trigger and removes/unlinks personal data from reports, reviews, leads, applications and owned listings without exposing the internal scrub function to client roles.
- [ ] Confirm submitter-requested lead erasure immediately blocks business-owner PII reads, and Admin-only completion redacts all lead contact fields and unlinks the submitter.
- [ ] Confirm the append-only erasure audit records request and completion actors/timestamps without copying lead PII, and is inaccessible to anon, authenticated and service_role. Verify each role is denied SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES and TRIGGER table privileges.
- [ ] Independently inspect all three FK indexes and assess whether representative query plans need additional indexes.
- [ ] Review frontend DOM rendering, output escaping, URL handling, form validation, and error paths for all Phase 3 pages.
- [ ] Confirm no payment, commission, refund execution, digital delivery, or payout capability was enabled by the Phase 3 changes.
- [ ] Record the exact successful CI run for the final PR #103 application-code SHA; do not rely on an earlier commit's green run.

Reviewer: **Not yet assigned**  
Reviewed commit SHA: **Not yet recorded**  
Independent decision: **Pending**

## Final Release Gate checklist

### Automated / disposable-environment gates
- [x] PR #101 required CI successful on final head `76d2958a03b40a256a078c808d240599c349912c` — [Run #2786](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51527956157).
- [x] PR #102 required CI successful on final head `db3d382b136b5177318e3fcf67cf7f28d7019ec3` — [Run #2788](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51528003402).
- [x] PR #103 application-code CI successful on `7330139269e865045f0a8ec3d5121573fcae467a` — [Run #2852](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51533237363), all 9 jobs passed, including Phase 3 ownership-guard runtime tests.
- [x] PR #104 CI successful on `a94991348ad7cfee9bd8be20871be909e11835d8` — [Run #2870](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51538625002), all 9 jobs passed, including Admin lead-erasure runtime, least-privilege ACL, owner PII lockout, migration inventory and browser smoke.
- [x] PR #105 security-test CI successful on `1d192f34395fac7e42dd52833626f073618ae6ca` — [Run #2916](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51550193926), all 9 jobs passed, including append-only erasure audit, request/completion actor attribution, the full table-privilege denial matrix and full-schema disposable PostgreSQL.\n- [x] Exact current PR #105 head `40b86ecd3c18b480733452dcd62172babe09948b` passed [Run #2925](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51552620118), all 9 jobs, including full-schema PostgreSQL, Phase 3 runtime/privacy tests, full SECURITY DEFINER ACL inventory, browser smoke, concurrency tests and fail-closed feature gates. This remains disposable CI evidence only.
- [x] PR #101 and PR #102 CI results verified against their current final head SHAs.
- [x] Full-schema migration application succeeds in disposable PostgreSQL in canonical order on Run #2852.
- [x] Public review and public marketplace listing column-level privilege assertions pass in the disposable runtime suite on Run #2852.
- [x] Marketplace RLS, RPC authorization, moderation, lead consent, job application, report, review, account-erasure and cross-seller job/business association runtime tests pass on Run #2852.
- [x] Foreign-key index runtime checks pass on Run #2852.
- [x] Static checks, migration inventory, GitHub Pages artifact checks and desktop/mobile browser smoke tests pass on Run #2852.
- [x] Existing refund, digital-delivery and payout gates remain fail-closed; seller-ledger and staging refund/payout race regression suites pass on Run #2852.

### External / operational gates
- [ ] Independent reviewer signs off against the checklist above.
- [ ] Hosted Auth signup, email confirmation, session refresh, password recovery and account deletion are tested using separately authorized staging credentials.
- [ ] Hosted Storage and RLS behavior are tested in an isolated staging project, not the canonical/live database.
- [ ] Privacy notice, consent wording, data retention, complaint handling and moderation operating procedures are approved by the project owner.
- [ ] Production rollback plan, backup/restore evidence, monitoring and incident ownership are documented.
- [ ] Project owner explicitly approves each intended merge/deployment separately after reviewing the evidence.



### Hosted staging execution plan

- PR #97 provides the manual-only hosted Auth/Storage isolation workflow. Its latest guarded branch already contains seller deactivation/demotion revocation and paid-buyer entitlement-retention checks, plus the protected Environment, exact HTTPS project-origin guard, protected project-ref denials and fail-closed fixture cleanup. Its 9/9 CI evidence validates the harness only; do not infer hosted runtime success from CI. PR #99 is a stale two-commit duplicate based on an older PR #97 ancestor; its older workflow lacks the latest Environment and target-safety hardening. The same demotion checks are already present in PR #97, so do not merge PR #99.
- The PR #97 workflow requires dedicated disposable Supabase staging project credentials and real synthetic-user JWTs. It enforces an exact HTTPS origin matching `STAGING_SUPABASE_PROJECT_REF`, rejects known protected project refs and custom ports, and runs inside the `disposable-supabase-staging` GitHub Environment. Configure required reviewers on that Environment before adding secrets. The project-ref secret remains an operator assertion; do not target Production.
- Required evidence: workflow run URL, staging project ref (non-production), test timestamp, synthetic fixture cleanup result, and pass/fail for anonymous, unpaid, cross-seller, cross-customer, entitled-buyer and demoted-seller access cases. Any failed fixture deletion must fail the workflow.
- Current status: **not run**; no staging credentials or independently authorized disposable project were supplied in this work session. Do not substitute mocked browser tests for this evidence.

## Release safety restrictions

Until every applicable gate above is complete and the project owner gives separate explicit approval:

- Keep PRs #101, #102, #103, #104 and #105 Draft; do not merge or deploy.
- Do not apply these migrations to any hosted or canonical database.
- Keep Refund Completion, Digital Delivery, payment execution, refunds and payouts disabled.
- Do not interpret green disposable CI as production readiness or independent security sign-off.
