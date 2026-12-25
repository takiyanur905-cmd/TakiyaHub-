# Sponsored Promotion readiness — Batch 6

## Current state
- Sponsored Promotion is TakiyaHub's own paid placement product, separate from Google AdSense and separate from classified listing boosts.
- Advertiser request, payment and publication are all structurally disabled.
- The public request button is disabled and the RPC rejects submissions while the database release flags are false.
- Admin can review a disposable/request record and issue or reject a BDT quote. A quote does not create an order, collect payment or publish a campaign.
- No default price or package has been invented; the quote is manually set by Admin.
- Every campaign record has `is_enabled=false` enforced by a database check.
- There is no public campaign view, impression/click event table, tracking pixel, payment capture or settlement logic.
- Future sponsored material must be visibly labelled “Sponsored” and must not be presented as an independent review or organic ranking.

## Before activation
1. Owner approves the placement inventory, pricing model, quote rules, campaign duration, cancellation and refund terms.
2. Build an authenticated advertiser checkout with a selected payment provider, signed webhook verification, idempotency, amount/currency matching and settlement reconciliation.
3. Define accounting treatment for gross campaign revenue, taxes/fees, refunds and any partner/platform share; reconcile to the existing ledger.
4. Add refund/cancellation handling before taking money; no paid campaign may publish until payment is verified and settled.
5. Add creative moderation and destination review, including prohibited products, misleading claims, malware/phishing destinations and copyright rights.
6. Ensure all paid placements are clearly labelled “Sponsored” on every page and device size; prevent ad/content confusion and accidental clicks.
7. If impressions or clicks are ever measured, define a privacy-preserving event policy, retention and consent requirements before adding tracking.
8. Run disposable database tests for concurrent payment, duplicate webhook, quote changes, refund, cancellation, time-window expiry and campaign scheduling.
9. Obtain separate owner approval before enabling request, payment or publication flags and before deploying.

## Release boundary
This batch is a request/quote workflow draft only. It does not collect money, activate campaigns, publish paid content, track impressions/clicks, or generate sponsored revenue. Keep all three flags and every campaign's `is_enabled` false until payment, refund, moderation and accounting gates pass.
