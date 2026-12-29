# TakiyaHub — production evidence capture plan for B06–B10 (29 December 2026)

## Purpose and current decision

This plan turns the existing B06–B10 blocker rows and owner worksheet into a non-duplicative evidence collection sequence. It does not repeat source audits and does not claim any production setting has been checked.

**Current status: B06–B10 remain OPEN / NOT VERIFIED.** No Supabase, Cloudflare, SMTP, DNS, hosting or production account was accessed in this step. No new external connection or permission was requested. Do not share credentials, secrets, identity documents, customer/seller records, raw HAR files, cookies, tokens or unredacted screenshots.

## Evidence status by blocker

| Blocker | What is still unknown | Minimum safe evidence summary | Dependency / release rule |
|---|---|---|---|
| B06 — Supabase production | Actual project region, enabled Auth/Database/Storage/Edge Functions, backup configuration, applicable subprocessors and locations. | Project region; each enabled product; Edge Function names and deployed/disabled status; backup/retention setting names; provider documentation/contract reference and date checked. Never include project secrets or user records. | Owner checks provider account privately. A source-code reference is not proof of a deployed service. |
| B07 — email and infrastructure providers | Actual Auth email sender/SMTP, hosting, DNS, CDN and logging providers used by each deployed site. | Provider and service name, purpose, role, known processing region, evidence type and date. Separate Marketplace from future public-site hosting. | Do not infer from old attempted SMTP configuration, source links or planned Cloudflare hosting. |
| B08 — browser storage/network | Actual first-visit and signed-in identifiers, cookies, local/session storage, IndexedDB, service workers, network destinations and infrastructure logs. | Redacted summary by flow: signed-out public page, login/signup/recovery, signed-in account and any enabled seller/buyer action; identifier category, destination/provider, purpose and consent behavior. | No public staging/deployment target currently exists for the standalone public site. Do not perform this as if production exists; run once after an approved target exists. |
| B09 — retention/deletion | Actual Auth/database/storage/backup/Edge Function/hosting/CDN log retention and seller identity-document retention/deletion. | For each record class: retention period or 'provider has not confirmed'; deletion trigger; backup expiry; legal hold/exceptions; lifecycle control and verification date. | Counsel must review the proposed schedule. The 30-day post-Admin-approval wait is not a universal retention period. |
| B10 — seller document security | Actual production seller application, Admin roles, private bucket policy, signed-link behavior/expiry and authorization boundaries. | Redacted role matrix; bucket private/public status; who can read/write; signed URL expiry; deny/allow test outcome using non-real test data; date and environment. | Do not test with real seller identity documents. No production account access or configuration change is authorized. |

## Collection order — avoid repeated checks

1. **B06 and B07 together:** owner privately checks provider dashboards/contracts once and records provider names, products, regions and relevant settings. Capture the Marketplace and any future public-site providers separately.
2. **B09 with B06/B07:** collect retention and backup settings during the same provider review; then obtain counsel's decision on seller-document retention and legal exceptions.
3. **B10 once:** after confirming the production environment, review seller-document access roles and perform one controlled allow/deny check with non-real test data. Do not change policies as part of evidence collection.
4. **B08 last:** only after a staging or public target is explicitly approved. Use a clean browser profile and one planned matrix covering signed-out and signed-in flows. Save only a redacted written summary.
5. Update the Privacy Policy once, after the complete verified evidence set is available. Do not edit it piecemeal based on assumptions.

## Evidence acceptance rules

- Every item must state checker, date, environment (production/staging/source-only), evidence type and remaining uncertainty.
- A provider's public documentation may support general service behavior, but account-specific configuration must be checked in the owner's account.
- A screenshot is optional; if used, crop/redact project IDs where unnecessary, email addresses, names, account identifiers, URLs with tokens, QR codes, customer data and all secret values before sharing. Prefer a short written summary.
- Never share passwords, API keys, service-role keys, SMTP credentials, recovery codes, session cookies, authorization headers, private keys, full identity documents, or raw network capture files.
- A 'not enabled' conclusion must be checked in the production account; absence of a source-code call alone is insufficient.
- If the owner cannot safely identify a setting, leave it **NOT CHECKED** rather than guessing. A qualified provider/support contact can clarify without sharing credentials.

## Owner-friendly summary template

Use this text-only pattern for each item when evidence becomes available:

- Blocker: B06 / B07 / B08 / B09 / B10
- Environment: production / staging / source-only
- Checked by and date:
- Provider/service or feature:
- What was confirmed (no secrets or personal records):
- Evidence type and where owner keeps it privately:
- What remains unknown:

## What can be done now without account access

- Reuse the existing `docs/PRIVACY_DATA_FLOW_SOURCE_AUDIT_2026-12-29.md` and `docs/OWNER_EVIDENCE_WORKSHEET_2026-12-29.md`; do not repeat their code inspections.
- Keep the current feature boundary statements unchanged: checkout/payment disabled, seller product-file upload disabled, buyer download/transfer fail-closed; seller application evidence upload exists in source but production controls remain unverified.
- Keep Privacy and Terms as drafts. Do not add invented processor names, regions, cookie statements, retention periods, deletion promises, or security guarantees.
- Do not connect accounts, request access, deploy staging, alter production settings, publish, or merge as a side effect of this evidence plan.

## Release decision

B06–B10 remain open until their respective account/provider evidence is privately checked and safely summarized. B08 additionally waits for an explicitly approved staging/public target. No release or monetization clearance is granted by this plan.