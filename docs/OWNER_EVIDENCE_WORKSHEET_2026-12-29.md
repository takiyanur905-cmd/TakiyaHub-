# TakiyaHub owner evidence worksheet — 29 December 2026

## Purpose and handling

This is an internal, pre-release evidence worksheet for closing the owner/provider/legal decisions identified in the public-site readiness audits. It is not a public policy, legal opinion, security certification, or proof that any production setting has been inspected.

**Do not paste passwords, API keys, service-role keys, access tokens, recovery codes, identity-document numbers, full identity documents, or private customer/seller records into this file, GitHub issues, or ChatGPT.** Record only non-sensitive outcomes, dates, provider names where verified, and a pointer to where the owner keeps the underlying evidence privately.

Use one of these statuses for each item: `NOT CHECKED`, `CHECKED — EVIDENCE SAVED PRIVATELY`, `OWNER DECISION NEEDED`, or `BLOCKED`. A checked item must identify who checked it, the date, and the evidence type without exposing secrets.

## 1. Legal operator and public contact

- [x] Owner reports reading the current Trade License and checking its QR code and online verification; both showed the details as correct. This is owner-verified evidence, not an independent check by the maintainer.
- [x] Owner confirms the trade name **“সরকার এন্টার প্রাইজ”**, sole-proprietorship form and current validity; owner reports QR-code and online verification both showed the details as correct. Status: **OWNER VERIFIED — QR / ONLINE CHECK** (owner-reported, not independently verified by the maintainer). Keep the legal trade name separate from the current public brand **“TakiyaHub Digital Marketplace”**. Qualified Bangladesh counsel must still approve exact contracting-party wording and any required public disclosures.
- [ ] Confirm whether a public postal address is legally required and whether the exact address is approved for publication.
- [x] Owner confirmed on 29 December 2026 that the existing public support/privacy email and phone are under the operator's control, monitored, and approved for public use. Actual signed-out delivery/response test remains outstanding.
- [ ] Obtain qualified Bangladesh legal review for the contracting party, governing law, forum, consumer obligations, seller terms, and complaints route.

**Release rule:** Do not publish a guessed legal entity, registration number, or address. Do not treat the brand label as a verified registered company.

### Public contact source inventory — 29 December 2026

The standalone public Contact page currently displays the business email and telephone links already listed in source. On 29 December 2026, the owner confirmed that both channels are controlled and monitored by the operator and approved their public use, including as contact channels for privacy requests and complaints. This is an owner confirmation, not an independently tested delivery result: a signed-out test, response/triage procedure, responsible reviewer, response target and legal-notice suitability remain to be established. Do not add inbox credentials, OTPs, private correspondence, or personal verification records to this repository.

## 2. Production data processors and locations

Owner checks in the actual production accounts and provider documentation:

- [ ] Supabase project region and enabled products (Auth, Database, Storage, Edge Functions, logs/backups).
- [ ] Supabase contractual processor/subprocessor and data-location information applicable to this project.
- [x] Source package/CDN path identified and version pin verified: jsDelivr `@supabase/supabase-js@2.121.0` in root `index.html`. Provider processing/retention terms and review of the selected SDK release remain outstanding.
- [ ] Auth email delivery provider, SMTP configuration owner, and any email subprocessors. Do not infer a provider from source code or an attempted configuration.
- [ ] Hosting, DNS, CDN, abuse/security logging and support providers actually used by the deployed public site and Marketplace.
- [ ] Any analytics, advertising, affiliate, payment, support, or other integrations enabled in production (including confirmation that none are enabled, where verified).

For each provider, privately retain the applicable contract/settings evidence. Record only: provider, service, purpose, data categories, processing role, known location/region, verification date, and unresolved questions.

## 3. Browser identifiers and network behavior

After a separately approved staging/deployment target exists, perform a clean-browser inspection before adding advertising or analytics:

- [ ] Inspect first-visit and signed-in browser storage: cookies, localStorage, sessionStorage, IndexedDB, service workers and cache.
- [ ] Inspect network requests, request destinations, and identifiers sent to Supabase, CDN, hosting, email, analytics, ads, affiliate or other providers.
- [ ] Check IP address, user-agent, referrer and server/CDN log handling using provider documentation/settings.
- [ ] Distinguish app-created identifiers from provider/hosting infrastructure logs.
- [ ] Repeat for signed-out public pages, login/signup/recovery, Marketplace account pages and any enabled seller/buyer flows.
- [ ] Save a redacted evidence summary; do not commit HAR files, session cookies, authorization headers, personal data or tokens.

**Important:** The absence of direct `document.cookie`, Google Analytics, or Meta Pixel code in inspected source does not prove that SDKs, hosting, CDN, Auth or infrastructure do not create or process identifiers.

## 4. Retention, deletion and seller verification documents

- [ ] Confirm production database backup retention and restore/expiry behavior with the provider.
- [ ] Confirm Auth, Edge Function, database, storage, hosting and CDN log retention.
- [ ] Confirm seller verification document storage bucket privacy, access controls, signed-link expiry and authorized roles.
- [ ] Set and approve a specific retention period and deletion trigger for seller identity/verification documents, subject to legal obligations.
- [ ] Confirm deletion request handling, Admin approval process, 30-day post-approval wait, cancellation, outstanding-obligation checks, and actual worker schedule/status in production.
- [ ] Confirm which records are anonymized, deleted, retained privately, or retained in backups, and for how long.
- [ ] Confirm the user-facing explanation for retained records and the route to challenge or ask about retention.

**Current source finding:** The account-deletion SQL uses a 30-day wait after Admin approval and the worker retains seller verification documents privately for legal review, but the retention duration for those documents is not defined in the inspected source. Do not describe 30 days as a universal retention period or promise immediate complete erasure.

## 5. Privacy requests and complaints

- [x] Owner approved the existing public support/privacy email and phone for off-login privacy requests and complaints; signed-out delivery test remains pending.
- [x] Owner will personally monitor and handle incoming requests; no alternate/backup person will be appointed or published.
- [ ] Define the practical off-login route for access, correction, deletion, objection and complaint requests, using the approved channels.
- [ ] Define proportionate identity verification that does not require sending identity documents through public chat or ordinary email by default.
- [ ] Document private receipt/case logging and urgent escalation steps that the owner can carry out personally. If the owner is unavailable, response may be delayed; do not imply continuous coverage.
- [x] Owner selected a 3-business-day target for initial acknowledgement/first response only. This is not a resolution deadline and is not approved as a public promise until counsel review.
- [ ] Define how the operator explains lawful/operational reasons for refusing or delaying deletion.
- [ ] Test that the contact route works from a signed-out browser.

## B04 proposed off-login privacy and complaint workflow — draft only, not approved

The following is an operational proposal for owner and qualified Bangladesh counsel review. It does not create a new public promise, does not authorize publication, and must not be marked complete until a real monitored channel and signed-out test are verified.

1. **Entry point:** use a clearly labelled “Privacy request / complaint” route reachable without login from the standalone public Contact page. Do not require account login to submit a privacy request.
2. **Request types:** allow the person to identify whether they seek access, correction, deletion, objection, account assistance, or wish to make a complaint. Collect only the minimum details needed to understand and route the request.
3. **Identity checks:** use proportionate verification tied to the sensitivity of the requested record. Do not ask users to send passwords, OTPs, full payment-card details, or identity documents through ordinary email or public chat. Any stronger verification method requires a secure, owner-approved channel and legal review.
4. **Triage and recordkeeping:** assign a private reference number; record received date, request type, responsible reviewer, actions, decision and closure date. Keep the record access-limited and apply an approved retention rule.
5. **Response target:** the owner selected a target of 3 business days for initial acknowledgement/first response only; this is not a resolution deadline and must not be published as a binding promise before counsel review.
6. **Owner-only coverage and escalation:** the owner personally handles requests; no alternate is appointed. Document a practical urgent-escalation procedure the owner can execute. If the owner is unavailable, response may be delayed; do not imply uninterrupted coverage. Legal notices, identity disputes, seller-document requests and requests affecting another person's rights require careful handling and counsel guidance.
7. **Closure:** explain the outcome and any lawful/operational limitation in plain language; record completion or reason for delay/refusal. Do not promise immediate deletion where legal holds, outstanding transactions or backup retention may apply.
8. **Pre-release test:** after the channel is approved, submit a harmless test from a signed-out browser, verify delivery to the monitored operator, confirm acknowledgement/triage ownership, and record redacted evidence privately.

**Owner decision update — 29 December 2026:** the owner approved the existing public email and phone, confirmed personal monitoring/handling, declined an alternate person, and selected a 3-business-day target for initial acknowledgement/first response only (not resolution). Still required before B04 closes: signed-out delivery test, private case/receipt logging, practical urgent escalation, proportionate verification, retention rules and counsel review. Do not imply backup coverage or uninterrupted response; no binding public response promise is approved yet.

## 6. Terms and feature-state confirmation

Before publishing final Terms, verify each statement against the deployed application and owner-approved business operation:

- [ ] Contracting party and governing law/forum are approved by qualified counsel.
- [ ] New checkout/order creation and payment gateway remain inactive unless separately approved and implemented.
- [ ] New seller digital-file uploads remain disabled unless separately approved and implemented.
- [ ] Buyer download/transfer remains fail-closed unless separately approved and implemented.
- [ ] Refund, payout, seller payable, support and dispute clauses describe only features that are actually enabled and legally reviewed.
- [ ] No clause promises delivery or refunds for a prior paid order without evidence of the applicable order and fulfillment obligations.
- [ ] Public Terms and Privacy copies match between root source and standalone Cloudflare package.

## 7. AdSense and affiliate preconditions

- [ ] Public hostname and hosting arrangement are selected and owner-approved.
- [ ] Public site is deployed only after legal/operator and privacy facts are verified.
- [ ] Live browser/crawler checks confirm public pages are reachable and coherent.
- [ ] Privacy disclosures are updated for actual ad/affiliate providers, cookies/identifiers, recipients, consent/opt-out choices and relevant data processing.
- [ ] Affiliate program is selected by the owner; current terms, traffic rules, commission conditions, payout threshold and tax treatment are reviewed and accepted by the owner.
- [ ] AdSense application, publisher ID, ad code, ads.txt, affiliate URLs and tracking are added only after separate explicit owner approval.
- [ ] No ads or tracking are placed on signed-out login or private account screens.
- [ ] AdSense approval and affiliate acceptance are treated as external decisions, never guaranteed.

## 8. Evidence log

Add one row per completed item. Do not include secrets or personal data.

| Item | Status | Checked by | Date | Evidence type / private location | Open question |
|---|---|---|---|---|---|
| Legal operator | OWNER VERIFIED — QR / ONLINE CHECK; COUNSEL PENDING | Owner | 29 Dec 2026 | Owner-reported QR/online Trade License verification, current validity and sole-proprietorship form; no private license data retained | Qualified Bangladesh counsel to confirm contracting-party wording, brand/legal-name distinction and required disclosures |
| Public contact | OWNER CONFIRMED — TEST PENDING | Owner | 29 Dec 2026 | Owner confirmation of control, monitoring and public-use approval; signed-out delivery test not yet performed | Verify successful delivery, response/triage ownership and legal-notice suitability |
| Supabase products/region | NOT CHECKED | | | | |
| Email provider | NOT CHECKED | | | | |
| CDN/hosting processors | NOT CHECKED | | | | |
| Browser storage/network | NOT CHECKED | | | | |
| Logs/backups retention | NOT CHECKED | | | | |
| Seller document retention | NOT CHECKED | | | | |
| Privacy request route | NOT CHECKED | | | | |
| Legal review | NOT CHECKED | | | | |
| Public hostname/deployment | NOT CHECKED | | | | |
| Ad/affiliate disclosure readiness | NOT CHECKED | | | | |

## 9. Release decision

The owner and reviewer should not mark this worksheet complete until every applicable item has evidence and the corresponding public documents have been reconciled. Any unresolved legal identity, provider, identifier, retention, privacy-request, or jurisdiction item keeps public policy finalization and monetization activation blocked.

This worksheet does not authorize deployment, account connection, DNS changes, production configuration changes, AdSense/affiliate applications, acceptance of third-party terms, payment activation, or PR merge.


## Owner-provided name update — 29 December 2026

The owner confirms the current Trade License business name as **“সরকার এন্টার প্রাইজ”**, sole-proprietorship form and validity, and reports that QR-code and online verification both showed the details as correct. Status is **OWNER VERIFIED — QR / ONLINE CHECK**; this is owner-reported, not independently verified by the maintainer. Keep this legal/trade name distinct from the current public brand **“TakiyaHub Digital Marketplace”**. No license image, number, QR payload, personal ID or private address is stored in this repository. Qualified Bangladesh counsel must still review the contracting-party wording and required disclosures; this worksheet does not itself authorize publication of the legal name.


## 10. Follow-up source-audit decisions — 29 December 2026

The source-only inventory in `docs/PRIVACY_DATA_FLOW_SOURCE_AUDIT_2026-12-29.md` adds the following specific checks. These are not claims that the relevant production services are enabled.

### Confirmed from repository source (not production-account verification)

- [x] Seller identity/business verification document upload is a separate implemented workflow using a private bucket named `seller-application-documents`. Do not confuse it with seller digital-product upload, which is disabled in the current browser configuration.
- [x] The cart and pending checkout reference are written to browser `sessionStorage`; do not inaccurately describe these specific app values as cookies.
- [x] The source contains a PortPos payment Edge Function accepting billing name, email, phone and address, but the current browser config sets `portposCheckoutEnabled: false`. Production deployment/use is not established.
- [x] The source contains a digital-download Edge Function, while the current browser transfer flag is false. Production deployment/use is not established.
- [x] The account-deletion SQL defines a 30-day cooling-off period after Admin approval. This is not a general data-retention promise.
- [x] Seller verification documents are described in the deletion SQL as retained privately for legal review. The source does not define a retention end date.
- [x] Supabase JS is loaded through jsDelivr using `@supabase/supabase-js@2`; the URL does not pin an exact patch/minor release.

### Owner/provider decisions still open

- [ ] Identify the exact Supabase project region and enabled production services; record only non-secret evidence.
- [ ] Identify the actual Auth email sender and any SMTP/email subprocessors. An attempted setup or source reference is not proof of live use.
- [ ] Confirm whether PortPos, download and file-validation Edge Functions are deployed and enabled in production. Do not share credentials or secrets.
- [ ] Approve a defensible retention period and deletion trigger for seller identity documents after qualified legal review; confirm whether storage lifecycle rules actually enforce it.
- [ ] Obtain actual backup, database, Auth, Edge Function, hosting and CDN log-retention details from provider settings/documentation.
- [ ] Confirm who can access seller identity documents, whether signed links are used in production, and their actual expiry/role controls.
- [ ] Approve a signed-out privacy-request route, monitored contact, proportionate identity-check procedure, response target and escalation route.
- [ ] Verify published support email/phone ownership and monitoring without placing personal verification records in GitHub.
- [ ] Approve the exact public legal-operator wording and any postal address only after privately matching current registration records and qualified Bangladesh legal review.
- [x] Pin Supabase JS to an exact version before the next authorized deployment: source currently pins `2.121.0`. [ ] Complete security/release review of that version and verify deployed network behavior before deployment.
- [ ] After a deployment target is separately approved, perform redacted browser storage/network checks for signed-out and signed-in flows.

### Safe evidence handling reminder

The owner does not need to upload a Trade License, NID, passport, tax identifier, private seller file, screenshot containing personal data, password, API key, service-role key, token or recovery code to ChatGPT or the repository for this checklist. For each item, record only a status, checker, date, evidence type and a private evidence location.

### Release gate

Keep Privacy Policy and Terms in draft state until all material provider, identifier, retention, deletion, privacy-request, legal-operator and jurisdiction facts have been verified and reviewed. Do not activate advertising, analytics, affiliate tracking, payment processing, digital downloads, DNS or hosting changes, or merge/deploy this PR as a side effect of completing this worksheet.

## Owner validity confirmation — 29 December 2026

The owner confirms that the current Trade License for **“সরকার এন্টার প্রাইজ”** is valid, identifies a sole proprietorship, and that QR-code and online verification both showed the details as correct. This is owner-reported verification, not an independent check by the maintainer. The printed validity line in the supplied image appeared to state **30 June 2027**; the QR/online verification result is separately owner-reported. No license image, number, NID, personal ID, QR payload or private address is stored here. Qualified Bangladesh counsel must still confirm exact contracting-party wording and required public disclosures before publication.


## Owner-supplied license image review — 29 December 2026

The owner supplied a Trade License image; its printed validity line appeared to state **up to 30 June 2027**. The owner separately reports that QR-code and online verification both showed the details as correct and confirms sole-proprietorship form and current validity. The image reading is not an independent authenticity or registry check. The legal-operator owner-evidence step is complete; qualified Bangladesh counsel review remains open. The image and personal identifiers are not stored in this repository.


### Supabase SDK CDN pin follow-up — 29 December 2026

A fresh read of the current branch's root `index.html` confirms the script URL is now pinned to `@supabase/supabase-js@2.121.0`. This supersedes the earlier source finding that it used floating `@2`. The exact version is pinned in source, but the release/security review of that version and actual deployed network/provider verification remain outstanding. The historical checkbox at line 153 records the earlier audit snapshot and should not be read as the current source state.


## Owner public-contact approval — 29 December 2026

The owner explicitly approved the existing Contact-page email and phone for public business contact and privacy/complaint requests, and confirmed operator control and monitoring. This records the owner's confirmation only. No message was sent and no signed-out delivery or response test was performed. Keep the operational privacy/complaint workflow and B04 open pending the remaining process and legal checks.


## Owner legal-form confirmation — 29 December 2026

The owner confirms that the Trade License identifies the business as a **sole proprietorship (Proprietorship / একক মালিকানা)**. Together with the owner's QR/online verification report, this completes the owner-evidence portion of the legal-operator check. The maintainer has not independently verified the issuing-authority record. Qualified Bangladesh counsel must still review the contracting-party wording, public-brand/legal-name distinction and required disclosures. No license image, number, NID, personal ID, QR payload or private address is stored here.


## B04 owner responsibility decision — 29 December 2026

The owner confirmed that the owner themself will monitor and handle privacy requests and complaints received through the existing approved public email and phone. This assigns the primary reviewer role by owner decision; it does not prove signed-out message delivery or establish response-time promises, absence coverage, escalation authority, or a legally reviewed procedure. Keep B04 open until the owner tests delivery from a signed-out browser, chooses realistic acknowledgement/resolution targets, defines backup/escalation for absence or complex matters, confirms proportionate identity checks and private case records, and obtains qualified Bangladesh counsel review. Do not publish a response-time promise yet.


## Owner privacy-request handling decision — 29 December 2026

The owner has decided to personally monitor and handle privacy requests and complaints received through the existing approved public email and phone. The owner also selected a target to send an initial acknowledgement/first response within **3 business days** of receipt. This is an owner-selected operational target, not a claim that every request will be fully resolved within 3 business days and not yet a published public promise. Signed-out delivery testing, a reliable received-date/case log, holiday/absence coverage, urgent escalation, proportionate identity verification, retention/recordkeeping and qualified Bangladesh counsel review remain outstanding. Do not mark B04 complete until those controls are verified and the public wording is separately approved.

### Backup coverage decision (29 December 2026)
- Owner decision: no backup person is required; the owner will personally handle privacy requests and complaints, including during periods of absence. No alternate contact/person should be published or represented as appointed.
- The owner-selected target remains initial acknowledgement/first response within 3 business days; this is not a full-resolution deadline.
- Operational limitation: if the owner is unavailable, response may be delayed. Before publication, confirm that the published contact channels can still receive messages and that the public wording does not promise uninterrupted coverage.


## Owner QR-code and online Trade License verification — 29 December 2026

The owner states that the Trade License QR-code check and online verification both showed the details as correct. The owner confirms the business name **“সরকার এন্টার প্রাইজ”**, current validity, and sole-proprietorship form. Status: **OWNER VERIFIED — QR / ONLINE CHECK**. This is the owner's report of the verification result, not an independent check by the maintainer. Do not upload or retain the license image, number, QR payload, NID or private address in the repository. The remaining legal gate is qualified Bangladesh counsel's review of the exact contracting-party wording, brand/legal-name distinction, and required public disclosures; no legal opinion or publication approval has been obtained.


### Owner-approved guide attribution — 29 December 2026

- [x] Owner approved **TakiyaHub Digital Marketplace** as the brand-level writer/publisher attribution for the four standalone public guides.
- [x] The attribution has been added to all four Cloudflare public guide pages in PR #159.
- [ ] A human editorial review of all four guides is still required; record the actual reviewer and date only after that review occurs. Do not imply individual authorship, professional credentials or expert endorsement.


## Counsel referral email dispatch — 29 December 2026

The owner explicitly authorized sending the prepared referral email. It was sent from the connected Gmail account to Chandpur District Bar Association at `chandpurdistrictbarassociation@gmail.com` with the subject “TakiyaHub Digital Marketplace-এর ব্যবসায়িক ও আইনগত নথি পর্যালোচনার জন্য আইনজীবী প্রয়োজন”. Gmail returned a sent-message ID and thread link. No Trade License image, number, QR payload, NID or other private identity document was attached. Delivery to/response from the recipient has not yet been confirmed; no individual lawyer has been identified or engaged, and no legal review or opinion exists. B03 remains open pending response and counsel engagement.


## Counsel referral delivery failure — 29 December 2026

Gmail returned a Delivery Status Notification (Failure) for the referral message to `chandpurdistrictbarassociation@gmail.com`: `550 Address not found`. The message was not delivered, and no response should be expected from that attempt. The Association's official contact page still lists that email and mobile `01819848458` (https://www.chandpurbar.org.bd/contact.php). Confirm the correct channel by the published phone or use the official website contact form; neither action has been taken. No individual lawyer is confirmed or engaged, and no legal opinion exists. B03 remains open.
