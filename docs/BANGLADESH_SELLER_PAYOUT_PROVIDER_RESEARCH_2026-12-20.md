# Bangladesh seller payout provider research — 2026-12-20

## Scope and decision boundary

This is public-information research only. No provider was contacted, account opened, credentials requested, paid service purchased, or payment initiated. Do not select or integrate a provider until the owner has reviewed eligibility, written fees, settlement terms, API permissions, and compliance requirements.

## Latest public-source findings (checked 2026-12-20)

### bKash

Official bKash business pages list B2C payout and APIs under Online Business, and Corporate & Enterprise disbursement for employees, retailers, DSOs, and partners. The corporate page requires the organization to submit a registration form and wait for contact. This makes bKash the leading candidate to ask about seller disbursement, but it is not proof that this specific marketplace model will be approved.
- https://www.bkash.com/en/business
- https://www.bkash.com/en/business/corporate-enterprise

### shurjoPay

Official REST API docs describe payment authentication, transaction initiation, and transaction verification with a sandbox. The public merchant FAQ describes funds being released to the merchant's registered business bank account after verification; public evidence reviewed does not confirm per-seller payout or split settlement.
- https://shurjopay.com.bd/frontend-developers/direct-integration-with-api
- https://www.shurjopay.com.bd/

### aamarPay

Its public FAQ says merchant disbursement occurs twice weekly on available working days and lists API support. Its public pricing page currently advertises 2.55% for Visa/Mastercard and 2.00% for bKash/Nagad etc. These are published pay-in merchant prices, not seller payout fees, and the final written quote may differ.
- https://aamarpay.com/index.php/faq
- https://aamarpay.com/pricing/

### SSLCOMMERZ

Its public pricing page currently advertises a Basic one-time fee of BDT 25,500 (non-refundable), 2.5% per successful standard transaction and 3.5% for AMEX. This is a customer payment gateway price, not proof of seller payout support.
- https://sslcommerz.com/pricing/

## Findings

### 1. bKash — strongest first candidate for direct seller disbursement

Official bKash Business information explicitly lists B2C payout and APIs under Online Business, and Corporate & Enterprise disbursement for employees, retailers, DSOs, and partners. This is the clearest public evidence found for a programmatic payout capability that may fit seller payments.

Official source: https://www.bkash.com/en/business

Still unverified for TakiyaHub:
- Whether a marketplace/platform may pay independent sellers under the proposed business model.
- Whether bKash will grant B2C/Corporate Disbursement API access to this business and what KYC/legal documents are required.
- Whether payouts may be initiated to seller personal accounts or require a particular account type.
- API documentation, sandbox access, limits, fees, settlement/funding model, reversals, callbacks, idempotency, reconciliation, and support SLA.

Decision: keep as the first provider to request a written eligibility/technical quotation for; not approved or integrated.

### 2. shurjoPay — gateway/merchant settlement evidence, not seller payout evidence

Official FAQ says the gateway accepts online payments, requires merchant onboarding documents including trade licence, TIN/VAT, NID and a business bank account, and settles collected funds to the registered merchant bank account on a weekly basis (subject to working days/verification). This describes settlement to the merchant, not an API for splitting/disbursing funds to individual marketplace sellers.

Official source: https://web2.shurjopay.com.bd/

Decision: possible customer pay-in candidate only after fees and merchant terms are obtained. Do not treat weekly merchant settlement as a seller payout API.

### 3. aamarPay — gateway and scheduled merchant disbursement; seller payout API unconfirmed

Its public FAQ describes merchant onboarding documents and says it disburses merchant funds twice weekly on available working days. It also advertises API support for custom integrations. The public information reviewed does not establish a seller-level payout/disbursement API or marketplace split-settlement facility.

Official sources:
- https://aamarpay.com/index.php/faq
- https://aamarpay.com/index.php/online-payment-gateway

Decision: possible pay-in/merchant settlement candidate; not a confirmed seller payout provider.

### 4. SSLCOMMERZ — pay-in gateway/merchant settlement; seller payout API unconfirmed

Its official product page advertises payment gateway APIs and settlement/reconciliation reports. The public information reviewed does not confirm a marketplace seller disbursement API.

Official sources:
- https://sslcommerz.com/payment-gateway/
- https://sslcommerz.com/faq/

Decision: possible pay-in candidate; do not infer seller payout capability from settlement reports.

## Recommended next sequence

1. Ask bKash Business for written confirmation that TakiyaHub's marketplace model is eligible for B2C/Corporate Disbursement API access to independent sellers.
2. Request the full API pack, sandbox, written fee schedule, per-transaction and daily limits, funding requirements, KYC list, settlement/reversal rules, callback/signature method, and support contacts.
3. In parallel, request written confirmation from shurjoPay, aamarPay, and SSLCOMMERZ whether they support marketplace split settlement or seller-level payout APIs; ordinary merchant settlement is not enough.
4. Compare only confirmed eligible offers. Do not store provider secrets in browser code; all signing, webhook verification, idempotency, reconciliation, and payout initiation must be server-side.
5. Preserve the database two-person rule: Admin A approves; a distinct authorized operator/service settles only after verified provider status. Webhook replay and duplicate requests must not create duplicate ledger entries.
6. Obtain owner approval for the selected provider and all costs before any paid onboarding or production activation.

## Current status

**No provider selected. No API credentials. No paid services. No payout integration.** The payout UI remains fail-closed. The database migration 010 is validated in disposable CI, but live Supabase schema compatibility, legacy-row preflight, real browser tests, and provider approval remain release blockers.


## Current engineering boundary

As of the latest live read-only inventory, no provider is onboarded or approved. No API credentials, webhook secrets, payout beneficiary configuration, or written seller-disbursement authorization exist in the repository or verified project state. Do not code a live transfer endpoint from generic gateway docs. The bKash candidate needs written confirmation and its actual approved API specification first. For gateway-only providers, merchant settlement to the platform bank account is not a substitute for paying individual sellers.


## Recheck — official provider pages (2026-12-21)

A fresh check of the official pages confirms and sharpens the earlier distinction between pay-in and seller disbursement:

- **bKash:** the Online Business page explicitly lists payment gateway, tokenized checkout, subscription payments, instant refunds, direct charges, B2C payout and APIs. Its Corporate & Enterprise page says organizations can digitally disburse payments to employees, DSOs, retailers and partners, and asks organizations to submit a registration form for review. This is the strongest public candidate for seller payouts, but the pages do not establish that an open marketplace may pay independent sellers, nor do they publish eligibility, fees, API docs, limits or settlement/reversal terms. Written approval remains mandatory.
  - https://www.bkash.com/en/business
  - https://www.bkash.com/en/business/corporate-enterprise
- **shurjoPay:** official developer docs confirm REST APIs for authentication, initiating payment and verifying payment, plus sandbox endpoints. The public merchant FAQ describes pooled funds being transferred to the merchant's registered business bank account after verification and weekly settlement. This is merchant settlement, not evidence of individual seller payout or split settlement.
  - https://shurjopay.com.bd/frontend-developers/direct-integration-with-api
  - https://shurjopay.com.bd/
- **aamarPay:** official FAQ currently describes merchant payout twice weekly and API support, but does not establish seller-level payout/split settlement. The twice-weekly statement should not be interpreted as an instant or per-seller payout service.
  - https://aamarpay.com/index.php/faq

**Updated conclusion:** bKash remains the first provider to approach for a written marketplace-seller-disbursement eligibility decision. shurjoPay and aamarPay remain pay-in/merchant-settlement candidates only unless they confirm seller-level disbursement in writing. No provider selected, no credentials, no paid onboarding, and no integration performed.
