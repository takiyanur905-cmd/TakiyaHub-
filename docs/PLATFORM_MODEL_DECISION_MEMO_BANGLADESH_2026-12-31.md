# TakiyaHub platform legal-role decision memo — Bangladesh-first

**Date:** 31 December 2026  
**Status:** INTERNAL DECISION AID — NO MODEL SELECTED; NOT LEGAL ADVICE

## Why this decision must precede launch

TakiyaHub cannot use one description in its seller agreement and a different one in checkout, receipts, payment-provider onboarding, tax records or public Terms. The legal role determines who sells to the buyer, who issues the receipt/invoice, who holds/receives money, who owes delivery/refunds, what seller settlement means and how revenue is booked.

The Digital Commerce Operation Guidelines 2021 define a marketplace to include a digital site/portal where one or more third parties supply goods/services and the transaction process is completed. The Guidelines also impose obligations directly on the marketplace owner, including product-description/quality accuracy, seller contracts and identity records, complaint handling, seller settlement and refund controls. Calling TakiyaHub an “intermediary” does not automatically remove those obligations.

## Model comparison

| Question | Marketplace/intermediary | Reseller / seller of record | Hybrid |
|---|---|---|---|
| Who contracts with buyer? | Third-party seller, with TakiyaHub providing marketplace service; exact wording needs counsel | TakiyaHub sells to buyer | Depends on product/transaction; must label each item |
| Who owns/licences product for resale? | Seller retains rights; grants platform distribution/display licence | TakiyaHub must acquire sufficient resale/distribution rights | Must be documented per item |
| Who is primarily responsible for fulfilment? | Seller fulfils; TakiyaHub still retains its statutory marketplace duties | TakiyaHub fulfils | Must be assigned per listing |
| Buyer payment recipient | Must match provider-approved marketplace collection/settlement model | TakiyaHub's approved merchant account | Potentially complex routing and separate ledgers |
| Seller payout | Marketplace pays seller; Guidelines clause 3.1.15 maximum 10 days after receiving sale price unless stated tripartite agreement applies | Not a seller payout for owned inventory; supplier payment terms apply | Both paths and accounting must be separated |
| Refund/complaint | Buyer-facing responsibility cannot be contracted away; seller cooperation and platform decision authority needed | TakiyaHub handles buyer remedy directly | Must allocate per product without confusing buyer |
| Tax/invoice | Commission/platform service revenue and seller's sale revenue need correct treatment; confirm NBR | Gross sale/revenue and cost of goods treatment; confirm NBR | Separate tax/invoice treatment per transaction |
| Data roles | TakiyaHub and seller may have distinct controller/processor roles depending on actual purposes | TakiyaHub may control buyer/order data and seller is supplier | Multiple role combinations |
| Main operational burden | Seller KYC, contract, payout ledger, provider approval, complaint oversight | Product rights/inventory, direct customer service, refunds and tax | Highest complexity and risk of inconsistent disclosures |

## Current TakiyaHub facts that affect the decision

- The intended product is a third-party digital-products marketplace with seller applications, seller upload and seller earnings/payout functionality.
- The existing draft architecture includes seller NET allocation and future seller payout controls.
- No seller onboarding, listing, live payment or payout is currently active.
- PortPos live application was rejected; no alternative provider's written approval for the actual marketplace collection/split-settlement model is evidenced.
- Owner previously preferred 0% platform commission, but this is not a final commercial schedule.
- The owner has not explicitly selected intermediary, reseller or hybrid.

## Decision questions — do not infer answers

1. Will each seller remain the legal seller to the buyer, or will TakiyaHub buy/licence products and resell them in its own name?
2. Who will be named as seller on the product page, checkout, receipt and refund notice?
3. Which provider has expressly approved collecting buyer money for this exact marketplace model and paying third-party sellers?
4. Who bears chargebacks, failed delivery, refunds and seller negative balances?
5. Who issues buyer receipts/invoices and seller settlement statements?
6. How will commission, tax/VAT, withholding and seller payout be booked?
7. Does the chosen model fit the actual Trade Licence business activity and DBID application category?

## Evidence required before the owner can choose safely

- Original current Trade Licence and activity description.
- DBID portal category/registration requirements for the actual model.
- Written provider confirmation that it supports the chosen marketplace model, seller payouts and same-method refunds.
- Accountant/tax position for platform commission vs gross resale revenue, invoices, VAT/BIN and withholding.
- Bangladesh counsel review of consumer-facing contract structure, seller agreement and responsibility allocation.
- Matching product-page, checkout, receipt, privacy notice and refund policy language.

## Provisional risk assessment (not a recommendation or legal opinion)

- The intended multi-seller architecture is operationally closest to an **intermediary marketplace**, but that label must not be selected solely because it sounds lower-liability or cheaper. The Guidelines place direct duties on marketplace operators.
- A **reseller** model may simplify buyer-facing accountability but requires real rights to resell, provider permission, correct accounting/tax treatment and the capacity to fulfil/refund as seller.
- A **hybrid** model should be avoided at initial launch unless there is a compelling commercial need and the user experience can clearly identify the seller for every item. It increases disclosure, accounting and provider-routing complexity.

No model is selected by this memo. The owner must approve the commercial model after the listed evidence is obtained; counsel must confirm the legal drafting before use.

## Release gate

**NO-GO:** no seller contract signing, public seller listings, payment collection, seller payout or buyer transaction until one model is selected and all corresponding documents, provider permissions, tax records and operational controls agree.
