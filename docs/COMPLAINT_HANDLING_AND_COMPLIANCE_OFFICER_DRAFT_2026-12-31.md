# TakiyaHub complaint handling and Compliance Officer operating draft

Date: 31 December 2026  
Status: INTERNAL DRAFT — NOT APPOINTMENT, NOT PUBLIC POLICY, NOT COMPLIANCE CERTIFICATION

## 1. Purpose and boundaries

This draft proposes an auditable process for buyer complaints, seller disputes, service issues and privacy/data requests. It is designed around the Bangladesh Digital Commerce Operation Guidelines 2021 complaint-handling provisions, including a complaint facility, a designated Compliance Officer, complaint records, arrangements for resolution within 72 hours and informing the buyer.

This document does not appoint anyone, prove that an inbox or phone works, create a functioning ticket system, or establish that TakiyaHub can currently meet the 72-hour requirement. Do not accept transactions until the actual process, responsible officer and coverage have been verified.

## 2. Separate request categories

Every incoming contact must be classified before processing:

| Category | Examples | Handling lane |
|---|---|---|
| Buyer complaint | Non-delivery, wrong/corrupt file, misleading listing, seller conduct, refund dispute | 72-hour complaint clock; order and seller escalation |
| Seller complaint/dispute | Rejected listing, account restriction, payout query | Seller case lane; do not mislabel as buyer complaint |
| Privacy/data request | Access, correction, deletion, objection, consent withdrawal | Restricted privacy lane; identity-proportionate verification and statutory response rules |
| Security incident | Account compromise, exposed file, suspected data breach | Urgent security lane; preserve evidence and escalate |
| General support | Login issue, navigation, feature question | Support lane; reclassify if a consumer complaint emerges |
| Legal/regulatory notice | Notice from authority, lawyer, court or regulator | Restricted legal-notice lane; immediate owner escalation |

Do not use the privacy acknowledgement target as a substitute for the buyer-complaint resolution requirement.

## 3. Approved contact channels and pre-launch test

The owner has approved the existing public email and phone for contact/privacy/complaint use and stated that the owner personally monitors them. That owner statement is not proof of successful delivery.

Before launch:
1. Send a harmless test message from a signed-out browser/device to each published channel.
2. Record sent time, received time, person who verified receipt and redacted evidence location.
3. Test phone reachability and voicemail/missed-call handling without exposing private account information.
4. Confirm how a buyer can submit a complaint without logging in.
5. Confirm the published Contact page clearly labels the complaint route and identifies the Compliance Officer only after a real appointment is made.

Never ask for passwords, OTPs, full card details, or identity documents through ordinary email, phone text or public chat.

## 4. Case register — minimum fields

Maintain a private, access-restricted register. A spreadsheet or case tool may be used only after access and backup controls are reviewed. Do not put case details in public GitHub issues.

Required fields:
- Unique case ID (for example TH-C-YYYYMMDD-001).
- Received timestamp with timezone; channel; signed-in/signed-out status.
- Complainant name/contact and a safe reply route.
- Category, urgency, short neutral summary.
- Order ID/item ID/product ID/seller ID only where relevant.
- Assigned Compliance Officer / case owner.
- 72-hour deadline for buyer complaints and next action due.
- Seller/provider contacted, timestamp and response.
- Actions, evidence references and decision history.
- Remedy offered/completed; refund/payment status if applicable.
- Resolution timestamp and buyer-notified timestamp/channel.
- Open/closed status; reason for delay or unresolved state; escalation record.
- Retention/deletion review date under an approved schedule.

Collect only what is needed. Store documents/evidence in a restricted location; avoid duplicating identity documents.

## 5. Buyer complaint 72-hour operating clock

For each buyer complaint:
1. Start the clock at actual receipt; preserve the original timestamp.
2. Immediately create the case and assign a named, authorized case owner.
3. Within the first triage, identify whether the issue concerns listing accuracy, file access, non-delivery, seller conduct, payment, refund, safety, fraud or privacy.
4. Notify the relevant seller/provider promptly where needed, sharing only necessary information.
5. Determine the lawful and technically available remedy. Do not promise a refund, replacement or delivery that the platform cannot authorize or fulfil.
6. Arrange resolution within 72 hours and inform the buyer of the outcome. If full resolution cannot be achieved, escalate immediately and obtain legal advice where required; an acknowledgement alone must not be recorded as resolution.
7. Record the final action, evidence, buyer notification and closure time.

A reminder or timer does not itself satisfy the requirement. The business must have a real person with authority, access to the relevant records and practical ability to resolve the complaint.

## 6. Suggested internal service levels (not public promises)

- Immediate: suspected account takeover, exposed personal data, malware, payment fraud or legal/regulatory notice.
- Same working session: create/assign every buyer complaint and identify the 72-hour deadline.
- Before 24 hours: contact the seller/provider and gather facts where required.
- Before 48 hours: Compliance Officer reviews the proposed remedy and any blockers.
- Before 72 hours: complete an authorized resolution and notify the buyer, or escalate as an exception with documented reason and legal review.

These are proposed internal checkpoints, not extensions of a statutory deadline. They must be tested against real staffing and service availability.

## 7. Compliance Officer appointment and coverage

A person must be formally designated by the business owner before public representation as Compliance Officer. The appointment record should state:
- Full name and role/capacity.
- Effective date and authority to access relevant complaint/order records.
- Authority and limits for refunds, seller contact, account restrictions and corrective action.
- Secure contact route and monitoring hours.
- 72-hour case ownership and escalation responsibility.
- Conflict-of-interest handling and restricted-data obligations.
- Absence/continuity plan, including who is authorized to act when the officer is unavailable.

The owner previously stated that they personally monitor and handle complaints and privacy requests and did not appoint an alternate. This draft does not assume that the owner has formally accepted the Compliance Officer appointment or that owner-only coverage can reliably meet the 72-hour requirement. Resolve this before transactions.

## 8. Privacy requests — separate restricted workflow

For access/correction/deletion/objection/withdrawal requests:
- Accept requests from signed-out users; do not force login where the user cannot access the account.
- Verify identity proportionately to the requested data and risk.
- Never request credentials or OTPs.
- Log purpose, received date, verification method, decision, actions and closure.
- Check open orders, seller balances, legal holds, required transaction records, backups and seller verification documents before deletion.
- Explain any lawful limitation and what was actually deleted or retained.
- Use a separately approved retention schedule. The account-deletion 30-day cooling-off period is not a blanket retention period.

The owner's selected three-business-day target is an initial acknowledgement/first-response target only; it is not a resolution deadline and must not be represented as satisfying buyer-complaint obligations.

## 9. Escalation matrix

| Trigger | Immediate action | Escalation |
|---|---|---|
| Suspected personal-data exposure | Restrict access, preserve logs/evidence, stop affected processing where safe | Owner + security lead/provider + qualified counsel |
| Payment mismatch/fraud | Freeze disputed settlement where authorized; preserve transaction evidence | Owner + authorized payment provider + counsel |
| Non-delivery/file defect | Verify entitlement and file state; prevent unsafe manual sharing | Seller + technical owner + Compliance Officer |
| Copyright/illegal content | Temporarily restrict access where justified; preserve report/evidence | Owner + affected rights holder + counsel |
| Threat, safety or law-enforcement notice | Preserve evidence; do not disclose beyond authority | Owner + qualified counsel/appropriate authority |
| Officer unavailable | Transfer only to a formally authorized alternate | Owner; do not imply coverage if none exists |

## 10. Pre-transaction acceptance checklist

- [ ] Owner formally appoints a Compliance Officer and records authority.
- [ ] Published contact channels pass signed-out delivery and phone tests.
- [ ] Public complaint route is reachable without account login.
- [ ] Private case register is operational and access-restricted.
- [ ] 72-hour deadline calculation and escalation have been exercised in a tabletop test.
- [ ] A realistic absence/continuity arrangement exists.
- [ ] Officer can access order, seller and refund evidence needed to resolve complaints.
- [ ] Refund/compensation authority and payment-provider constraints are documented.
- [ ] Buyer notification and case closure evidence are retained.
- [ ] Privacy requests are separated from buyer complaints and have their own verification/retention process.
- [ ] Qualified Bangladesh counsel checks the final appointment, public wording and operational interpretation.

## 11. Evidence record

Record only non-sensitive evidence here:
- Appointment record location: NOT PROVIDED.
- Signed-out email delivery test: NOT DONE.
- Signed-out phone test: NOT DONE.
- Complaint register: NOT CREATED/VERIFIED.
- 72-hour tabletop exercise: NOT DONE.
- Absence coverage: NOT ESTABLISHED.
- Counsel review: NOT OBTAINED.

## 12. Source starting points

- Ministry of Commerce — Digital Commerce Operation Guidelines 2021: https://mincom.gov.bd/pages/static-pages/694032dc35ce18e1c0563903
- Bangladesh Government Press Gazette entry (4 July 2021): https://www.dpp.gov.bd/bgpress/index.php/document/get_extraordinary/40432

This internal draft must be checked against the official Gazette text and current law by qualified Bangladesh counsel before public adoption.
