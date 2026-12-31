# TakiyaHub buyer refund, cancellation and digital-delivery remedy policy — working draft

**Date:** 31 December 2026  
**Status:** INTERNAL WORKING DRAFT — NOT FOR PUBLICATION OR LIVE TRANSACTIONS

## 1. Purpose and controlling principles

This draft prepares a Bengali buyer-facing policy for a Bangladesh-first digital-products marketplace. It is not a legal opinion or final policy. The Digital Commerce Operation Guidelines 2021, applicable consumer law, payment-provider rules and any later binding law prevail. Bangladesh counsel must confirm how each provision applies to downloadable digital products, licences, subscriptions, services and partial digital fulfilment.

No sale may occur until:
- the actual legal operator and seller-of-record model are verified;
- DBID and other applicable registrations/approvals are completed;
- the approved payment route and same-method refund capability are tested;
- complaint handling and Compliance Officer coverage are operational;
- the final Bengali policy is published before checkout and accepted in a recorded manner.

At present, TakiyaHub is not accepting live payments or orders. This document does not activate refunds or transactions.

## 2. No blanket digital-product exclusion

A statement such as “all digital products are non-refundable after download” must not be used as a blanket rule. Issuing a download link or recording a download does not by itself settle whether a buyer has a statutory claim. Assess the actual facts: whether the file was supplied, whether it matches its description/licence, whether it is usable, whether access was authorized, whether a defect was corrected, and whether a mandatory legal remedy applies.

Any digital-content-specific limitation or exception must be expressly reviewed by Bangladesh counsel against current law before use.

## 3. Case categories and minimum evidence

| Case | Evidence to check | Initial handling |
|---|---|---|
| Seller fails to supply | Paid status from authorized provider; promised delivery/access deadline; file and entitlement state | Apply statutory refund route and notify buyer |
| Force majeure / cannot supply | Full payment; event and inability to fulfil; order timestamp; buyer notification | Notify within 48 hours and refund full amount within following 72 hours, subject to counsel confirming application |
| Wrong or materially misdescribed file | Listing snapshot, licence, file hash/version, delivery logs, buyer description | Investigate; correct/replace or refund as required |
| Corrupt, incomplete or inaccessible file | File integrity scan, storage state, signed-link/access logs, supported format | Restore safe access or provide remedy; do not blame buyer without evidence |
| Duplicate or unauthorized charge | Provider transaction references and settlement statement | Escalate to provider; never mark unpaid/uncertain transaction as paid |
| Partial order issue | Per-item price, entitlement, delivery evidence, seller allocation | Decide at item level where lawful; preserve unaffected paid items |
| Buyer unable to receive/use item | Buyer communications, stated compatibility and access requirements, delivery proof | Assess facts and applicable legal exception; reasoned decision |
| Cancellation before fulfilment | Order/payment status, listing and contract terms, seller-of-record | Stop fulfilment if possible and apply disclosed lawful cancellation terms |

Collect only information needed to decide the case. Never ask for passwords, OTPs or full card details.

## 4. Statutory timing rules to build into operations

The Digital Commerce Operation Guidelines 2021 include, among other things:
- **Force majeure:** if after full payment the seller cannot supply due to a cause beyond control, notify the buyer within 48 hours and refund the full amount within the next 72 hours; do not compel the buyer to purchase another product instead.
- **Seller failure after advance payment:** refund the full amount using the same payment method within a maximum of 10 days, excluding the payment provider's processing time as stated in the Guidelines; the relevant transaction charges are borne by the marketplace/seller as prescribed; inform the buyer.
- **Complaint handling:** operate a real complaint channel, maintain records, designate a Compliance Officer and arrange resolution within 72 hours in accordance with the Guidelines.

These are separate clocks and must not be collapsed into one generic “refund within 10 days” promise. The exact triggering event, treatment of digital delivery and interaction with other current law require counsel confirmation. Acknowledging a complaint is not the same as resolving it.

## 5. Buyer-facing process (proposed)

1. Buyer contacts the public complaint channel without needing to sign in.
2. Case is timestamped; buyer receives a case reference and safe reply route.
3. Compliance Officer checks order, provider settlement, item, seller, file and entitlement evidence.
4. If needed, seller is asked for evidence using a controlled channel and a short internal deadline.
5. Decision is recorded: remedy, reason, applicable legal basis, amount, payment method and item access impact.
6. Refund is initiated only by an authorized person through the approved payment route. The buyer is told when it is initiated and what provider processing time remains.
7. Technical entitlement changes are item-scoped. Refund of one item must not revoke unrelated paid items unless the lawful contract and facts require otherwise.
8. Buyer is notified of the outcome; case register records decision, payment-provider reference, notification and closure time.

Do not promise a refund initiation date that the platform/provider cannot meet. Do not substitute store credit, wallet balance or another product where the Guidelines require a monetary refund through the original payment method.

## 6. Refund authorization and accounting controls

Before launch, define a maker-checker process:
- Requester records case and proposed amount.
- Independent authorized reviewer verifies provider settlement, order/item amount, prior refunds and seller liability.
- Refund is executed only through a provider-approved merchant route.
- Provider transaction ID, refund reference, fees and timestamps are recorded.
- Duplicate refund attempts are idempotently blocked.
- Seller payable adjustments follow the signed commercial schedule and applicable law.
- A seller balance or future earnings must not be treated as a substitute for the buyer's required timely refund.
- Reconcile the provider statement to the order ledger and buyer notification.

The previously discussed 0% platform commission is not a refund fee schedule and does not establish who bears statutory refund costs.

## 7. Digital entitlement rules

- Paid status must be confirmed from trusted provider evidence, not a buyer screenshot or self-declared transaction ID.
- No download entitlement before verified payment and fulfilment authorization.
- A refund for one product revokes only that product's entitlement where partial order fulfilment remains valid.
- Preserve access to unaffected items.
- Revocation must invalidate new access while retaining necessary audit evidence.
- Do not delete the underlying file or evidence if required for legal, complaint, accounting or security retention.
- Do not claim production behavior is compliant until the actual hosted service passes tests.

## 8. Public disclosure fields required before checkout

The final Bengali checkout/policy must state, clearly and before payment:
- seller-of-record and TakiyaHub's role;
- product name, file format, version, language, compatibility and licence scope;
- full price and applicable fees/taxes;
- delivery method and expected access time;
- support and complaint channels;
- cancellation and refund categories, applicable time limits and same-payment-method route;
- how a partial refund affects only the relevant digital item;
- any lawful, specific digital-product limitation, only after counsel approval.

No term may waive mandatory rights or make an unsupported “no refunds under any circumstances” claim.

## 9. Pre-launch tests

- [ ] No-payment / unpaid order cannot download.
- [ ] Provider-pending or mismatched payment cannot grant entitlement.
- [ ] Verified payment creates the correct item entitlement once only.
- [ ] Force majeure case timer and buyer notification rehearsal.
- [ ] Seller-failure refund uses same provider method and records fees/timestamps.
- [ ] Duplicate refund race is safely blocked.
- [ ] Partial refund revokes only the refunded item.
- [ ] Unaffected items remain downloadable.
- [ ] Refund and complaint notifications are delivered and logged.
- [ ] 72-hour complaint workflow is exercised with real officer and absence coverage.
- [ ] Provider statement reconciliation and seller payable adjustments pass.
- [ ] Public Bengali policy matches checkout, seller agreement, app behavior and actual provider terms.

## 10. Unresolved owner/legal/provider decisions

- Confirm platform model: intermediary, reseller or hybrid.
- Confirm legal operator/contracting party against original licence and tax records.
- Confirm which party is seller-of-record and issues receipts/invoices.
- Obtain written provider approval for the actual commercial use and refund flow.
- Confirm tax/VAT and refund-fee treatment.
- Obtain counsel's written view on applying the 2021 Guidelines to downloadable digital content, defective files, buyer cancellation and any digital-content exception.
- Approve final Bengali wording and seller allocation schedule.
- Formally appoint the Compliance Officer and establish cover.

## 11. Official starting sources

- Bangladesh Government Press, official Gazette entry for Digital Commerce Operation Guidelines 2021 (4 July 2021): https://www.dpp.gov.bd/bgpress/index.php/document/get_extraordinary/40432
- Official Gazette PDF: https://www.dpp.gov.bd/upload_file/gazettes/40432_35501.pdf
- Ministry of Commerce page: https://mincom.gov.bd/pages/static-pages/694032dc35ce18e1c0563903
- DBID official application instructions: https://dbid.gov.bd/index.php/application-info
- DBID official FAQ: https://dbid.gov.bd/faq

**Release decision: NO-GO for live sales or refund promises until the legal model, payment route, real complaint operation, digital-product interpretation and final Bengali policy are verified.**
