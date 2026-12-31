# TakiyaHub public legal-page gap review

Date: 31 December 2026
Scope: Read-only review of the four public HTML pages in PR #159 at the reviewed branch HEAD before this audit commit. This is a maintainer's issue-spotting checklist, not a Bangladesh legal opinion, compliance certification, or permission to publish.

Reviewed files:
- privacy.html (before review blob SHA eb7b8e4a4ba9fe014751f846ceb6d7aadc58e93b)
- terms.html (before review blob SHA c0d58e860d48d5e108efe9129c90981c9efb700a)
- contact.html (before review blob SHA a3e76b713dcaadd2abb28a5dbe48eabae5e00125)
- about.html (before review blob SHA 838f4643f4fd2f33b956142f86dd5603cd678a15)

## Overall disposition

Keep these pages labelled as drafts pending legal and factual verification. Do not present them as final legal terms or evidence that the marketplace is open for transactions. Existing wording correctly discloses that payment and seller upload are not active and that the public brand is not being represented as a registered company. Preserve those caveats.

## Page-by-page findings

### privacy.html

1. **Controller identity and contact role — blocking.** It identifies a public brand and owner-reported trade-licence name but does not state a counsel-approved data-fiduciary/controller identity and capacity. Confirm the actual individual/sole-proprietor contracting party and address for formal notices before publication.
2. **Incomplete data inventory — blocking.** It lists account/profile/seller application/order/technical data, but not a verified field-by-field inventory, purposes and legal basis for each field, mandatory/optional status, recipients, processing locations, cross-border transfers, or retention/deletion periods.
3. **Provider facts not verified — blocking.** Supabase and third-party CDN are named generically. Confirm actual production project region, Auth/email provider and SMTP, hosting/CDN, logs, analytics, support inbox, backup/storage providers, subprocessors, and their current terms/contracts. Do not infer production data flows from source code or disposable CI.
4. **Consent and withdrawal — blocking.** The page does not explain how consent is presented, recorded, withdrawn, and separated from contract/legal-obligation processing. Add only after the real UI and lawful bases are confirmed.
5. **Data-subject requests — blocking.** “Use account facilities” is insufficient for a signed-out person or someone whose account is inaccessible. Publish a dedicated request route, identity-proportionate verification, acknowledgement, decision/response process, exceptions, and escalation; test that the mailbox/phone actually receives requests.
6. **Deletion and retention — blocking.** The stated 30-day waiting period and possible retention of seller verification documents have no stated legal/operational basis or schedule. Confirm actual implementation, case states, cancellation, backups, legal holds, and deletion propagation. Create category-specific schedules; do not apply a blanket period to all personal data.
7. **Security and breach process — material.** Current generic security language does not describe the actual controls, incident contact or legally required escalation. Counsel must verify statutory obligations and applicable regulations before adding promises.
8. **Cookies/advertising — conditional.** The page says AdSense and affiliate tracking are not active. Keep that statement true; before enabling either, identify cookies/SDKs, third-party recipients, consent/opt-out controls, and update the notice.

### terms.html

1. **Contracting party and legal address — blocking.** Legal operator, sole-proprietor capacity, notice address and dispute forum are intentionally unresolved pending counsel.
2. **Pre-contract Bangla disclosures — blocking before any sale.** Current draft has no actual product price/total payable amount, product-specific licence/use rights, delivery method and timing, cancellation, refund eligibility/process/time, complaint route, or seller identity. The page says payment is inactive, which is appropriate for the current non-transactional release. Before checkout, disclose all applicable terms in Bangla on the product/checkout flow, not only in a general terms page.
3. **Digital-product delivery and defects — blocking before sale.** Define when delivery is considered complete, download/access period, file compatibility/format, corrupted or inaccessible files, duplicate purchase, unauthorised/copyright-infringing content, and item-level refund/access revocation. Ensure terms match actual code and seller contracts.
4. **Seller role allocation — blocking before third-party listings.** The draft says seller is responsible for rights but does not define seller-of-record, platform/intermediary duties, content moderation/takedown, seller verification, taxes/invoices, complaints, settlement, reserves/chargebacks, refunds, or indemnity. Obtain counsel-approved seller agreement and consistent buyer terms.
5. **Liability clause — blocking.** “Not a guarantee” wording is too general; ensure no exclusion contradicts mandatory consumer rights or statutory duties.
6. **Payments and fees — conditional.** Current non-active statement is clear. Before enabling any method, name the authorised payment provider and exact merchant model, disclose fees/taxes and settlement/refund routes, and verify provider permission in writing.
7. **Reviews and ratings — conditional.** If reviews are enabled, ensure genuine buyer review eligibility, moderation limited to lawful grounds, and no suppression/deletion contrary to applicable guideline requirements. Product currently has no published catalogue in known evidence.

### contact.html

1. **Complaint channel and compliance officer — blocking before marketplace operation.** Contact details are visible, but page does not identify a designated compliance officer or explain complaint logging, acknowledgement, escalation and resolution. The Digital Commerce Operation Guidelines address complaint facilities, a compliance officer, and resolution/communication within 72 hours. Confirm an operational rota and evidence, not just a policy statement.
2. **Privacy requests mixed with general support — material.** Add a clearly named privacy/data request route and process, with a safe verification method; never request passwords or OTPs.
3. **Service availability — material.** Clearly distinguish technical support from formal legal notices and buyer/seller complaints. Confirm phone/email ownership and signed-out deliverability before publication.

### about.html

1. **Business identity — blocking.** It appropriately distinguishes brand from owner-reported trade-licence name, but does not state a counsel-approved legal operator name/capacity or address. Verify exact spelling and current validity against the original licence and registry; owner report is not independent verification.
2. **Marketplace status — material.** Retain explicit statements that payment, seller file upload and transaction functions are inactive until live checks prove otherwise.
3. **Business model — blocking before listings.** Clarify whether TakiyaHub sells its own products, hosts third-party sellers, or both, and how a buyer can identify the responsible seller for each listing.

## Cross-document legal and operational controls

- Digital Commerce Operation Guidelines 2021: verify the applicability of Bangla pre-sale terms, marketplace/seller written agreements and seller identity records, transaction records, settlement timing, complaint channel/compliance officer, and complaint handling. The exact obligations must be mapped to the platform's actual model and digital-only goods; counsel should confirm any interpretation or exception.
- Personal Data Protection Act 2026: document lawful basis, purpose, data-subject rights, disclosure limits, security, retention, and processing records. Reconcile any transaction-record retention duty with personal-data minimisation and retention rules category by category.
- Consumer Rights Protection Act 2009: ensure public claims, product descriptions, advertising/affiliate disclosures, delivery commitments and refund promises are not deceptive and can actually be fulfilled.
- DBID: verify current official application requirements and sequence with the DBID authority; the application is owner-identity-bound and has not been made. Do not publish a DBID number before issuance.
- Tax/VAT, trade licence scope, e-TIN/BIN applicability, intellectual property and digital-content licensing require professional review for this precise business model.

## Owner / external dependencies (not actions for maintainer to impersonate)

- Provide the original trade licence and any registry/QR verification evidence privately to qualified counsel; do not put identity documents in public repository.
- Counsel must confirm legal operator wording, contractual party, applicable registrations/DBID, tax treatment, marketplace liability, privacy compliance and final versions of all agreements.
- Owner must appoint/confirm a compliance officer and ensure actual complaint coverage, escalation and records.
- Owner must approve any fee, engagement, identity-bound application, public publication, deployment, or payment activation.

## Official starting sources for counsel verification

- Ministry of Commerce, Digital Commerce Operation Guidelines 2021: https://mincom.gov.bd/pages/static-pages/694032dc35ce18e1c0563903
- Bangladesh Government Press Gazette entry (4 July 2021): https://www.dpp.gov.bd/bgpress/index.php/document/get_extraordinary/40432
- Personal Data Protection Act 2026, BDLaws: https://bdlaws.minlaw.gov.bd/act-details-1692.html?lang=en
- Consumer Rights Protection Act 2009, BDLaws: https://bdlaws.minlaw.gov.bd/act-print-1014.html
- DBID official application information: https://dbid.gov.bd/index.php/application-info

## Release decision

No legal sign-off. No publication approval. No production readiness claim. Keep PR #159 Draft and unmerged. This audit is an internal checklist only; it does not amend the public policy text, apply for DBID, appoint a compliance officer, verify the trade licence, or activate commerce.

## Priority follow-up — complaint deadline and owner-only coverage (31 December 2026)

The Digital Commerce Operation Guidelines 2021 state that buyer complaints must be recorded, arrangements made for resolution within 72 hours, and the buyer informed. This is a complaint-resolution requirement, not merely an acknowledgement target. The owner's selected target of an initial acknowledgement/first response within 3 business days is therefore not a substitute and may be later than the guideline's 72-hour window.

Current owner decision: the owner personally handles requests and complaints; no alternate person is appointed. This does not yet establish that every marketplace complaint can be resolved within 72 hours, especially during owner absence or where a matter needs seller/provider/legal input. Do not publish a claim that the 72-hour requirement is satisfied, and do not open buyer transactions while the complaint process cannot reliably meet applicable requirements.

Required safe work before any transaction release:
1. Keep a private complaint register with a unique case reference, received timestamp, buyer contact, order/item reference where relevant, complaint category, assigned owner, action history, resolution timestamp, buyer-notified timestamp, and evidence pointer. Restrict access; never store passwords, OTPs or unnecessary identity documents.
2. Distinguish buyer product/service complaints from privacy/data-subject requests and general technical support. Apply the applicable statutory deadline to each category; do not reuse the 3-business-day privacy acknowledgement target as a buyer-complaint resolution deadline.
3. Add an operational 72-hour clock, urgent flag and escalation checklist. A clock or reminder alone does not resolve a complaint; the owner must have authority and practical ability to provide a remedy.
4. Before publication, verify the designated Compliance Officer appointment/role, contact route, signed-out receipt, recordkeeping, owner availability and seller/provider escalation. The current owner-only/no-alternate decision must be reassessed if it prevents reliable coverage.
5. Any public response-time promise, final compliance-officer designation and complaint remedy wording must match the actual process and be reviewed against the current official Gazette and the platform's precise marketplace model.

This follow-up is an internal release blocker and issue-spotting note only. It does not appoint an officer, create a complaint system, change public pages, or certify compliance.

