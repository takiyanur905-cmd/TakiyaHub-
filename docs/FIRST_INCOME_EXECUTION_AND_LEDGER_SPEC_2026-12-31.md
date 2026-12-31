# TakiyaHub first-income execution plan and accounting ledger specification
**Prepared:** 31 December 2026  
**Status:** INTERNAL BUILD SPECIFICATION — NOT A LIVE PAYMENT CONFIGURATION, NOT LEGAL/TAX CLEARANCE  
**Objective:** Remove avoidable blockers to first lawful revenue while preserving a zero/low-cost path.

## 1. First-income strategy: prioritised tracks

### Track A — Affiliate referrals (prioritise first)
This can avoid TakiyaHub collecting buyer funds or holding seller balances. It still requires:
- a live, stable public site with working navigation, contact, privacy, terms and affiliate disclosure;
- original, useful content and accurate product/service claims;
- an affiliate program that accepts the operator and Bangladesh payee, a genuine approved account, and compliance with program terms;
- disclosure near affiliate links; no fabricated reviews, self-clicks, spam or incentivised clicks unless expressly permitted;
- verified payee identity, payout threshold/method, receiving-bank acceptance and tax records;
- a review of Bangladesh tax, VAT, foreign-exchange and reporting treatment for the particular income.
No affiliate account, approval, link, earnings or payout is verified by this document. Do not publish an active affiliate link until the program approves the account and the link is tested.

### Track B — AdSense (prepare in parallel; approval is not guaranteed)
Before applying:
- deploy the real public site and test every route on mobile and desktop;
- ensure original, substantive content rather than placeholders, duplicated or thin pages;
- verify privacy, contact, about, terms and navigation;
- remove broken links, misleading claims, prohibited content, artificial traffic and policy circumvention;
- verify site ownership and publisher payee details;
- do not place ads until approval and correct code installation.
Google controls approval, ad serving and payment timing; no income is guaranteed.

### Track C — Digital-products marketplace (separate release gate)
Do not treat this as the quickest first-income route until:
- marketplace/intermediary or reseller model and contracting party are decided;
- seller KYC and signed seller agreement exist before third-party listings;
- at least one genuine seller and rights-cleared product are approved and published;
- secure buyer delivery, item-level refunds, complaint handling and transaction records are verified;
- a lawful, provider-approved collection and payout route is available;
- owner identity, DBID/registration, tax/bank requirements and customer disclosures are reconciled.
PortPos live application was rejected. Manual payment must remain disabled until the exact business collection route is authorised in writing. Do not use personal-wallet commercial collection without provider permission.

## 2. Execution order and evidence

| Order | Work item | Completion evidence | Stop condition |
|---|---|---|---|
| 1 | Finish PR #159 checks | All required workflows green on exact latest head | Any failed check or stale head |
| 2 | Verify public-site package | Reproducible artifact and route smoke tests | Missing artifact or broken route |
| 3 | Publish after owner release approval | Exact URL, commit and live HTTP/mobile smoke evidence | No release approval or identity mismatch |
| 4 | Affiliate readiness | Program terms reviewed, application decision and approved tracking-link test | Program rejects geography/payee or terms |
| 5 | AdSense readiness | Site policy review, ownership verification and application status | Thin content, broken pages or identity mismatch |
| 6 | Marketplace release | Seller, product, payment, delivery, refund and legal gates pass | Any missing gate |

The assistant can prepare code, content, tests and application drafts. The owner must personally complete identity verification, accept third-party terms, provide truthful legal/tax/bank information and approve public release or money movement.

## 3. Minimum append-only accounting ledger

Use double-entry or equivalently balanced immutable journal entries. Never edit or delete a posted transaction; reverse it with a linked correcting entry. Each event requires:
- immutable event UUID and unique idempotency key;
- event type, source object/type/id, provider and provider reference;
- effective_at and recorded_at in UTC; display in Asia/Dhaka;
- currency and integer minor-unit amount (never binary floating point);
- legal payee/supplier identity snapshot and public brand in separate fields;
- actor, approval state, approver and audit metadata;
- related order, seller, product, refund, invoice, payout and ad/affiliate statement IDs;
- evidence reference, not raw credentials or secrets.

### Required event families
1. Marketplace: buyer payment received, seller gross entitlement, platform fee, payment fee, VAT/tax, refund payable, refund paid, chargeback, seller payable, seller payout, payout reversal and seller debt offset.
2. Public monetisation: affiliate commission accrued, affiliate adjustment/reversal, foreign remittance received, bank fee, FX conversion gain/loss, withholding tax, AdSense revenue accrued and AdSense payment received.
3. Corrections: journal reversal, credit/debit note reference and reconciliation adjustment with reason and approval.

### Illustrative account buckets (accountant must approve final chart)
- cash/bank/provider clearing;
- buyer funds held for sellers / seller payable;
- seller receivable or recovery balance only if contractually and legally supported;
- platform commission/service revenue;
- own-product sales revenue only if reseller/principal model applies;
- affiliate income and advertising income;
- refunds/chargebacks payable;
- provider/bank fees;
- VAT payable, withholding tax payable and income tax expense/payable;
- FX gain/loss and unmatched-receipt suspense.
Do not record seller gross proceeds as platform revenue by default. Classification depends on the selected legal model and accountant approval.

## 4. Reconciliation reports

Daily:
- provider collections vs order payments vs bank/MFS settlement;
- unmatched receipts, duplicate references, reversals and failed refunds;
- seller payable aging and approaching settlement deadlines.

Monthly:
- gross buyer collections, seller entitlement, platform fee, refunds, provider fees, payouts and closing seller liability;
- AdSense/affiliate statements vs platform statements vs inward bank remittance;
- foreign currency amount, bank conversion rate, bank charges and net BDT credited;
- VAT/tax category split, invoice/credit-note register, withholding tax and supporting evidence;
- opening balance + journal debits/credits = closing balance, by currency and account.

## 5. Controls before real money

- Unique provider reference and idempotency constraint prevent duplicate credit.
- Browser/client cannot write ledger rows or mark payment paid.
- Payment is marked paid only after verified provider/bank evidence and authorised reconciliation.
- Maker-checker approval for refunds, payouts, manual adjustments and tax corrections.
- Seller payable is never silently used as platform cash or revenue.
- Payout deadline monitor alerts before the applicable seller settlement deadline.
- Item-level refund creates balanced reversing entries and does not revoke unrelated product access.
- Signed download access is revoked only for the refunded item and expires.
- Ledger export is read-only, access-controlled and retains source evidence.
- Secrets, full bank credentials, NID scans and payment PINs never appear in ledger notes or logs.

## 6. Required automated acceptance tests

1. Duplicate provider callback creates one payment credit only.
2. Browser/user cannot directly insert or update a journal entry.
3. Payment is not marked paid without verified provider/bank evidence and authorised reconciliation.
4. Partial refund creates balanced reversing entries and does not revoke unrelated item access.
5. Seller gross, platform fee, provider fee, tax and seller net reconcile exactly to the smallest currency unit.
6. Payout deadline is calculated from the legally relevant receipt timestamp and alerts before due.
7. A payout reversal restores seller payable without creating platform revenue.
8. AdSense/affiliate accrual reconciles to statement and bank credit, including FX and bank fee.
9. Journal export reproduces balances and retains a complete audit trail.
10. Unauthorised role cannot read another seller's ledger or private evidence.

## 7. Release decision checklist

- [ ] Exact latest CI green.
- [ ] Public site deployed and live routes tested.
- [ ] Affiliate provider and/or AdSense account actually approved.
- [ ] Payee name and receiving bank details verified against owner records.
- [ ] Bangladesh tax/VAT/foreign-remittance classification checked for the actual revenue stream.
- [ ] Accounting ledger, access controls and reconciliation reports implemented and tested before marketplace money movement.
- [ ] Required registrations and public disclosures completed by the owner.
- [ ] Owner approves each public launch or money movement.

**No income, approval, registration or deployment is represented as complete until documentary evidence exists.**
