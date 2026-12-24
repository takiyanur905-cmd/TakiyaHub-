# Phase 3 Marketplace Security Review & Release Gate

Status: **Draft evidence pack — not an independent approval or release authorization.**

Scope: PR #101 (Marketplace verticals), PR #102 (foreign-key indexes), and PR #103 (workflow status guards). All SQL runtime evidence must come from disposable PostgreSQL. No canonical/hosted database changes are permitted as part of this review.

## Evidence index

| Area | Evidence | What it demonstrates | Limitation |
|---|---|---|---|
| Marketplace schema and RLS | `supabase/migrations/20261224120000_phase3_marketplace_verticals.sql` | Additive tables, RLS policies, explicit client grants, moderation and consent RPCs | Source review is not an independent approval |
| Marketplace runtime | `supabase/tests/phase3_marketplace_verticals_runtime.sql` | Synthetic customer/seller/admin isolation, consent stamping, moderation, reports, reviews, and account-erasure paths | Disposable fixtures do not prove hosted Auth/provider configuration |
| FK indexes | `supabase/migrations/20261224130000_phase3_foreign_key_indexes.sql` and `supabase/tests/phase3_foreign_key_indexes_runtime.sql` | Three Phase 3 child-side indexes exist and are valid | Does not replace query-plan review on representative production-scale data |
| Workflow status boundary | `supabase/migrations/20261224140000_phase3_workflow_status_guards.sql` | Employer/business-owner status transitions are constrained; submitters can only request erasure of their own lead, with RLS allowing only that request | Latest regression run must pass before this change is accepted |
| Public review column grants | `supabase/migrations/20261224150000_phase3_public_review_column_privileges.sql` | Anonymous visitors can read display-safe review fields but not reviewer UUIDs, moderation identities or internal notes | Latest runtime test must prove column-level grants on PostgreSQL |
| Workflow regression coverage | `supabase/tests/phase3_marketplace_verticals_runtime.sql` | Employer cannot withdraw an applicant's application or forge lead erasure; lead submitter cannot mark a lead contacted/qualified; owner cannot forge submitter erasure | Independent reviewer should inspect fixture identities and RLS assumptions |
| CI | [PR #103 workflow run 2811](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51529478903) | Retests submitter-only erasure RLS, owner-only operational statuses, public review column grants and the complete disposable-schema suite | Queued at the time this evidence pack was updated; do not mark passed until all required jobs succeed |
| Prior regression result | [PR #103 workflow run 2798](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51529101636) | Exposed that the submitter erasure path was blocked by RLS; the follow-up migration now adds the narrow submitter-only erasure policy and stronger error-specific tests | Failed as expected; superseded by run 2811, which must pass |
| Earlier full-schema baseline | [PR #103 workflow run 2794](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51528708519) | Full-schema disposable PostgreSQL, migration gates, browser smoke and static checks passed before the final submitter-specific guard refinement | Not a substitute for run 2798 |
| FK-index CI | [PR #102 workflow run 2788](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51528003402) | FK-index migration and runtime check passed | PR remains Draft and unmerged |

## Independent reviewer checklist

An independent reviewer who did not implement these changes should record reviewer identity, date, commit SHA, findings, and explicit pass/fail for each item.

- [ ] Review the complete diff of PR #101 against its actual base, including every SQL policy, grant, trigger, RPC and frontend call site.
- [ ] Confirm every new table has RLS enabled and that anon/authenticated table privileges match the intended access matrix.
- [ ] Confirm public reads expose only approved/published records and never private lead/application/report data; anonymous service-review access must exclude reviewer IDs, moderation IDs and internal notes.
- [ ] Confirm seller/employer ownership checks cannot be bypassed by changing owner IDs, business IDs, job IDs or status values.
- [ ] Confirm the lead submitter can only request erasure of their own lead; the business owner can only update operational lead states; neither can impersonate the other.
- [ ] Confirm applicants cannot read another applicant's application and employers can read only applications for their own jobs.
- [ ] Confirm consent text and timestamps are server-validated/stamped and cannot be rewritten by clients.
- [ ] Review every SECURITY DEFINER function for fixed search_path, explicit authorization, null handling, least-privilege EXECUTE grants, and safe row locking where needed.
- [ ] Confirm report submission rejects self-reporting and unavailable targets; moderation decisions are audited and cannot be replayed on already-resolved reports.
- [ ] Confirm service reviews require the authenticated customer, completed order, verified payment, completed delivery, and no applicable refund; verify duplicate review prevention.
- [ ] Confirm profile deletion invokes the anonymization trigger and removes/unlinks personal data from reports, reviews, leads, applications and owned listings without exposing the internal scrub function to client roles.
- [ ] Independently inspect all three FK indexes and assess whether representative query plans need additional indexes.
- [ ] Review frontend DOM rendering, output escaping, URL handling, form validation, and error paths for all Phase 3 pages.
- [ ] Confirm no payment, commission, refund execution, digital delivery, or payout capability was enabled by the Phase 3 changes.
- [ ] Record the exact successful CI run for the final PR #103 head SHA; do not rely on an earlier commit's green run.

Reviewer: **Not yet assigned**  
Reviewed commit SHA: **Not yet recorded**  
Independent decision: **Pending**

## Final Release Gate checklist

### Automated / disposable-environment gates
- [ ] PR #101 required CI successful on its final head SHA.
- [ ] PR #102 required CI successful on its final head SHA.
- [ ] PR #103 latest required CI successful on its final head SHA.
- [ ] Full-schema migration application succeeds in disposable PostgreSQL in canonical order.
- [ ] Marketplace RLS, RPC authorization, moderation, lead consent, job application, report, review and account-erasure runtime tests pass.
- [ ] Foreign-key index runtime checks pass.
- [ ] Static checks, migration inventory, GitHub Pages artifact checks and desktop/mobile browser smoke tests pass.
- [ ] Existing refund, digital-delivery, payout and seller-ledger gates remain fail-closed and pass their draft regression suites.

### External / operational gates
- [ ] Independent reviewer signs off against the checklist above.
- [ ] Hosted Auth signup, email confirmation, session refresh, password recovery and account deletion are tested using separately authorized staging credentials.
- [ ] Hosted Storage and RLS behavior are tested in an isolated staging project, not the canonical/live database.
- [ ] Privacy notice, consent wording, data retention, complaint handling and moderation operating procedures are approved by the project owner.
- [ ] Production rollback plan, backup/restore evidence, monitoring and incident ownership are documented.
- [ ] Project owner explicitly approves each intended merge/deployment separately after reviewing the evidence.

## Release safety restrictions

Until every applicable gate above is complete and the project owner gives separate explicit approval:

- Keep PRs #101, #102 and #103 Draft; do not merge or deploy.
- Do not apply these migrations to any hosted or canonical database.
- Keep Refund Completion, Digital Delivery, payment execution, refunds and payouts disabled.
- Do not interpret green disposable CI as production readiness or independent security sign-off.
