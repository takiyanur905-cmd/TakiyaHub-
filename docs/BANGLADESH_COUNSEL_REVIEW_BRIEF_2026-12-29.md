# TakiyaHub — Bangladesh counsel review brief (29 December 2026)

## Purpose and status

This is an internal issue brief to help a qualified Bangladesh lawyer review the proposed public-site Privacy Policy and Terms. It is not legal advice, a legal opinion, a completed consultation, or permission to publish. No lawyer has been engaged or consulted through this work. PR #159 remains Draft, open and unmerged.

This brief consolidates the existing policy-accuracy, privacy-data-flow, deployment-path and Contact/About audits. It does not repeat those audits and does not treat source inspection as proof of production behavior.

## 1. Operator identity and contracting party

- The owner identifies the Trade License business name as **“সরকার এন্টার প্রাইজ”** and reports that the QR-code and online verification both returned matching/correct information. The owner says the current license is valid.
- The owner also confirms the license identifies a sole proprietorship. Treat the QR/online result and legal-form reading as **owner-verified evidence**, not an independent verification performed by this maintainer; no private license image, number or QR payload is stored here.
- Qualified Bangladesh counsel must still confirm the legally correct contracting-party wording, how the trade name relates to the public brand, and any required address/registration disclosures before publication.
- Do not put the license image, number, QR, NID, private address or other identity evidence in the repository or public website.
- **TakiyaHub Digital Solutions** is the selected public brand/display name. It must not be described as a registered company or legal entity unless verified.
- Counsel should advise the correct contracting-party wording, legal form, proprietor/business name presentation, notice address requirements, and whether any additional registration or disclosure is required before public operation.

## 2. Terms issues requiring legal advice

Please review and advise on:
1. Correct contracting party and how the brand relates to the verified operator.
2. Applicable Bangladesh laws, governing law, jurisdiction and dispute forum.
3. Consumer rights, complaint handling, statutory notices and any required public business/address disclosures.
4. Seller-versus-platform responsibilities, product legality, intellectual property, seller verification and moderation.
5. Whether any seller-facing terms or buyer-facing marketplace claims create obligations before checkout/payment is enabled.
6. Age/children wording: do not insert a minimum age or claim age-screening exists unless the owner confirms it and counsel approves.
7. Refund, cancellation, delivery, payout and dispute wording: do not promise these services or processes unless enabled and operationally verified.

## 3. Privacy and data-protection issues requiring legal advice

Existing source audit identifies these categories/flows, subject to production confirmation:
- Account registration/login email and password; display-name metadata; password reset/confirmation and profile changes.
- Profile display name, phone, role and active status.
- Seller application: legal name, shop name, description, phone, business identifier type/number, primary evidence and optional supporting files. Source indicates a private seller-application document bucket; production access controls remain unverified.
- Browser sessionStorage: cart IDs/quantities and a pending checkout reference. Do not call this a cookie. Supabase Auth/browser SDK storage and provider identifiers still require live verification.
- Supabase JS is loaded from jsDelivr in inspected source; actual deployed path and current processor/subprocessor list, regions and contracts need owner/provider confirmation.
- Hosting, DNS, CDN, SMTP/email, logs, backups, Auth/database/storage retention and data locations are not established by source review.

Counsel should advise on applicable privacy/data-protection obligations, lawful purposes/bases, notices, data-subject rights, identity verification proportionality, cross-border processing, processor contracts, breach handling, retention/deletion and any mandatory language or timelines.

## 4. Current feature boundaries in inspected source

The current inspected browser source indicates:
- New checkout/order creation and payment gateway are disabled.
- New seller digital-product file uploads are disabled.
- Buyer download/transfer is fail-closed (DIGITAL_FILE_TRANSFER_ENABLED = false).
- Seller application identity/business evidence upload is implemented in source and is distinct from seller product-file upload.
- PortPos/payment and download-related function source may exist, but deployment/configuration and live processing are unverified.
- No AdSense publisher code, active affiliate tracking, analytics pixel or live monetization approval is established in the inspected package.

Final legal text must not imply disabled features are available or dormant source code is active processing.

## 5. Privacy request and complaint route

A proposed off-login request/complaint workflow exists in the owner worksheet, but it is not approved or operational. Before publication, owner/counsel must settle:
- a verified, monitored signed-out contact route;
- request types and proportionate identity checks;
- who receives, reviews and escalates cases;
- legally appropriate acknowledgement/response targets;
- secure case records and retention;
- complaint escalation and closure wording.

The existing Contact/About audit records that email/phone links exist in source, but ownership, monitoring, response capacity and acceptance of legal notices are not verified. Do not promise a response time or represent those channels as verified legal-notice endpoints yet.

## 6. Retention and deletion

The 30-day wait described in the current draft is a post-Admin-approval cooling-off period, not a general data-retention period. Seller verification-document retention has no defined source period. Auth, database, storage, backup, Edge Function, hosting and CDN log retention are unknown. Counsel should advise the retention schedule and lawful exceptions after the owner obtains provider evidence.

## 7. Existing evidence to consult (avoid re-auditing)

- docs/PUBLIC_POLICY_CONTENT_ACCURACY_AUDIT_2026-12-29.md
- docs/PRIVACY_DATA_FLOW_SOURCE_AUDIT_2026-12-29.md
- docs/CONTACT_ABOUT_RELEASE_AUDIT_2026-12-29.md
- docs/PUBLIC_DEPLOYMENT_PATH_AUDIT_2026-12-29.md
- docs/PUBLIC_SOURCE_COPY_PARITY_AUDIT_2026-12-29.md
- docs/FINAL_RELEASE_BLOCKER_REGISTER_2026-12-29.md

## 8. Decisions and evidence still needed from owner

- Owner reports QR-code and online verification of the current Trade License; counsel must review the resulting legal form and contracting-party wording.
- Approve the exact legal operator/contracting-party wording only after counsel's advice.
- Verify and approve public contact details and a monitored complaint/privacy route.
- Obtain provider facts for Supabase products/region, SMTP/email, hosting/CDN/DNS, logs, backups and retention.
- Confirm actual deployed seller-document access controls and enabled flows.
- Approve final policy wording after counsel review.

## Release instruction

Until the above is resolved, keep Privacy and Terms as drafts. Do not publish this brief, upload private legal evidence, create or deploy a Cloudflare project, change DNS, activate ads/affiliate tracking/payments/downloads, accept provider/program terms, merge PR #159, or claim legal/AdSense/affiliate approval.

## Referral outreach and primary legal reference — 29 December 2026

The owner authorized a prepared referral email to Chandpur District Bar Association (`chandpurdistrictbarassociation@gmail.com`) to request an experienced Bangladesh lawyer and fee/timeline information. Gmail returned `550 Address not found`, so the email was not delivered. The owner subsequently authorized use of the Association's official contact form, but it has not been submitted because no supported browser/form-submission capability was available in the work session. No individual lawyer has yet been confirmed or engaged; this brief has not been reviewed by counsel and must not be treated as legal advice or approval.

Primary source for counsel to verify: Ministry of Commerce, **Digital Commerce Operation Guidelines 2021**, published in the Bangladesh Government Press Extraordinary Gazette on 4 July 2021: https://www.dpp.gov.bd/bgpress/index.php/document/get_extraordinary/40432. Please verify the current legal status, amendments, related rules and precise applicability to TakiyaHub's digital-products/services marketplace. In particular, advise on transaction-record retention, Bengali-language marketplace terms, seller information/agreements, complaints and redress, refund/payment handling, and any marketplace-specific registration or disclosure obligations. No clause is assumed applicable solely from this internal brief.


## Brand-name reconciliation — 29 December 2026

The owner-approved current public brand/display name is **TakiyaHub Digital Solutions**. This is the owner-approved public brand/display name; it is distinct from the Trade License business name. The legal trade name remains **“সরকার এন্টার প্রাইজ”** (sole proprietorship, owner-verified by QR/online check as reported by the owner). Counsel must advise the exact contracting-party disclosure; this document does not itself establish legal approval.


## Referral delivery correction — 29 December 2026

Gmail returned a Delivery Status Notification (Failure) for the referral email to `chandpurdistrictbarassociation@gmail.com` with `550 Address not found`. The email was not delivered; no response should be expected from that attempt. The Association's official contact page currently lists the same email address and mobile `01819848458`: https://www.chandpurbar.org.bd/contact.php. The next step is to confirm the proper referral channel by the published phone or use the official website contact form. Neither a phone call nor contact-form submission has been made. No lawyer has been engaged and no legal review/opinion exists.

### Updated primary data-protection law reference — 29 December 2026

The Bangladesh Government Press records publication on 10 April 2026 of the **Personal Data Protection Act, 2026 (Act No. 63 of 2026)**. This Act supersedes the earlier 2025 Ordinance and 2026 amendment ordinance; counsel must review the authoritative Bangla text and confirm commencement details, implementing rules/notices, cross-border processing, data-subject rights, controller/processor duties, breach handling, retention/deletion and any transition provisions as they apply to TakiyaHub. Official Gazette index: https://www.dpp.gov.bd/bgpress/index.php/document/extraordinary_gazettes_monthly/2026-04-02 ; official law database: https://bdlaws.minlaw.gov.bd/act-1692.html . The Act is not interpreted here and no Privacy Policy wording is approved by this note. The 2021 Digital Commerce Operation Guidelines remain a separate primary reference and must be assessed alongside the 2026 Act and other applicable laws.

### Personal Data Protection Act 2026 — commencement points for counsel — 29 December 2026

The official Bangladesh Gazette index records the **Personal Data Protection Act, 2026 (Act No. 63 of 2026)** as published on 10 April 2026, pages 16435–16462. Section 1(3) states that, except section 23 and sections 31–35, the Act is deemed to have come into force on 6 November 2025; the excepted provisions commence on a date fixed by Government notification in the Gazette after the statutory 18-month period. Section 44 repeals the Personal Data Protection Ordinance, 2025 and the 2026 amendment ordinance. Counsel must verify any subsequent commencement notification, rules/regulations, authentic English text and regulator notices directly before advising. Official Gazette index: https://www.dpp.gov.bd/bgpress/bangla/index.php/document/extraordinary_gazettes_monthly/2026-04-14 ; official law database: https://bdlaws.minlaw.gov.bd/act-1692.html .

For TakiyaHub, counsel should specifically map the actual data flows (account and seller application data, identity/business evidence, contact requests, browser/session identifiers, hosting/CDN/email/Supabase records) against lawful processing, transparency, consent/other legal basis, data-subject rights, security, retention/record-keeping, breach response, cross-border transfer and controller/processor obligations. Do not assume the deferred sections are already in force or that their later commencement postpones the rest of the Act. This is an issue list, not a legal interpretation or compliance finding.

### Referral channel authorization and actual submission status — 29 December 2026

The owner authorized use of Chandpur District Bar Association's official website contact form after the referral email bounced. The form was not submitted: no supported browser/form-submission capability was available in this work session. Do not record this as a sent referral or expect a response. The official contact page remains the next verified channel to use manually or through an authorized browser: https://www.chandpurbar.org.bd/contact.php. No lawyer is engaged and no legal opinion exists.
