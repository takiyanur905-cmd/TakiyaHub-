# TakiyaHub owner evidence worksheet — 29 December 2026

## Purpose and handling

This is an internal, pre-release evidence worksheet for closing the owner/provider/legal decisions identified in the public-site readiness audits. It is not a public policy, legal opinion, security certification, or proof that any production setting has been inspected.

**Do not paste passwords, API keys, service-role keys, access tokens, recovery codes, identity-document numbers, full identity documents, or private customer/seller records into this file, GitHub issues, or ChatGPT.** Record only non-sensitive outcomes, dates, provider names where verified, and a pointer to where the owner keeps the underlying evidence privately.

Use one of these statuses for each item: `NOT CHECKED`, `CHECKED — EVIDENCE SAVED PRIVATELY`, `OWNER DECISION NEEDED`, or `BLOCKED`. A checked item must identify who checked it, the date, and the evidence type without exposing secrets.

## 1. Legal operator and public contact

- [ ] Read the current Trade License or applicable government registration record.
- [ ] Record the exact legal operator name privately; distinguish it from the display brand “TakiyaHub Digital Solutions”.
- [ ] Confirm whether a public postal address is legally required and whether the exact address is approved for publication.
- [ ] Confirm the official support/privacy email and phone are controlled by the operator.
- [ ] Obtain qualified Bangladesh legal review for the contracting party, governing law, forum, consumer obligations, seller terms, and complaints route.

**Release rule:** Do not publish a guessed legal entity, registration number, or address. Do not treat the brand label as a verified registered company.

## 2. Production data processors and locations

Owner checks in the actual production accounts and provider documentation:

- [ ] Supabase project region and enabled products (Auth, Database, Storage, Edge Functions, logs/backups).
- [ ] Supabase contractual processor/subprocessor and data-location information applicable to this project.
- [ ] Browser library delivery provider and exact package/CDN path (source currently references jsDelivr for Supabase JS).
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

- [ ] Approve a working privacy/support contact monitored by the operator.
- [ ] Define an off-login route for access, correction, deletion, objection and complaint requests.
- [ ] Define proportionate identity verification that does not require sending identity documents through public chat or email by default.
- [ ] Set a realistic response target, escalation path, and complaint recordkeeping process.
- [ ] Define how the operator explains lawful/operational reasons for refusing or delaying deletion.
- [ ] Test that the contact route works from a signed-out browser.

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
| Legal operator | NOT CHECKED | | | | |
| Public contact | NOT CHECKED | | | | |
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

The owner reports the current Trade License business name as **“সরকার এন্টার প্রাইজ”**. Keep this legal/trade name separate from the **TakiyaHub** public brand. This is a recorded owner statement, not independent document verification. The worksheet's Legal operator item remains **NOT CHECKED** until the current license/official record and legal form are checked privately; no license image, number, personal ID, or address is required in this repository. Do not publish this name in public pages until the owner separately approves the exact disclosure and qualified Bangladesh legal review confirms the contracting-party wording.
