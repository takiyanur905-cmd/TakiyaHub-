# TakiyaHub payment and refund integration specification

Status: design requirements only. No provider has been selected, no payment API is connected, and no real funds may be accepted.

## 1. Existing boundary

- Customers create unpaid orders through `create_order(jsonb)`; product prices and seller IDs are read from the database.
- The browser must never mark an order paid.
- `record_verified_order_payment(...)` is restricted to the trusted `service_role` backend. It must be called only after an independently verified provider event.
- Payment records are unique by provider/reference and the order has a one-verified-payment constraint.
- Ledger journals are immutable and intended to balance.
- The seller payout-request workflow is request/approval/accounting only. Admin marks a request paid only after verifying an external transfer; no bank/MFS payout is initiated by the application.

## 2. Provider selection gate (before implementation or spending)

Compare providers against all of these requirements before choosing one:
- Bangladesh merchant eligibility and required business documents.
- Hosted checkout or tokenized payment flow; no card/bank credentials handled by TakiyaHub.
- BDT support, fees, settlement schedule, reserves/holds, refund and partial-refund support.
- Signed webhooks, documented signature verification, event IDs, retry/replay behavior, and sandbox environment.
- Merchant dashboard reconciliation and dispute/chargeback process.
- Seller settlement/payout support only if explicitly offered and contractually approved.
- Setup, monthly, transaction, refund, chargeback and payout costs in BDT.
- Written confirmation of legal/contractual suitability for the marketplace model.

Do not select a provider based only on marketing claims. Record provider, fee schedule, contract status, sandbox credentials owner, and approval before enabling integration. No paid service may be activated without the owner's explicit cost approval.

### Preliminary Bangladesh provider screening (public information, 2026-12-21)

This is a shortlist for written clarification, not a provider selection or approval to register/pay.

| Provider | Publicly visible cost / onboarding | Marketplace-specific risk to resolve |
|---|---|---|
| SSLCOMMERZ | Basic package lists BDT 25,500 non-refundable setup and 2.5% per successful transaction (3.5% AMEX). | Its published merchant terms say the merchant may not resell or subcontract the gateway service. Written confirmation is essential before considering a multi-seller marketplace. Digital-goods acceptance, split settlement/submerchant and refund workflow must be confirmed. |
| aamarPay | Public pricing page lists no monthly fee, 2.55% cards and 2.00% bKash/Nagad etc. under aamarGrowth, but says one-time fee is quote-based. | FAQ says service is offered to Bangladeshi registered companies. Public information does not establish multi-seller split settlement or submerchant payouts. Confirm digital product acceptance, marketplace model and refund API in writing. |
| shurjoPay | No fixed setup/TDR amount is publicly stated on the reviewed pages; merchant registration leads to a quotation. | Public onboarding asks for Trade License, TIN/VAT, NID, business bank account and a sub-merchant agreement (BDT 300 stamp paper). Public FAQ says weekly settlement and describes refunds/disputes, but does not prove automated per-seller split payout. Confirm whether the agreement supports this exact marketplace model. |

Sources reviewed: SSLCOMMERZ pricing and merchant terms; aamarPay pricing and FAQ; shurjoPay FAQ/onboarding pages. Public rates can change and are not a binding quote. All prices exclude unknown taxes, bank charges and contract-specific terms. No account has been opened and no provider has been contacted.

**Current decision:** do not integrate or select any provider yet. First obtain written answers to: (1) is a multi-vendor marketplace permitted, (2) can each seller be onboarded as a sub-merchant, (3) can gross receipts be split/settled per seller or only to the platform's business bank account, (4) are digital downloadable goods permitted, (5) are full and partial refunds supported by API and signed webhooks, (6) who bears chargebacks/refund shortfalls, and (7) exact setup, transaction, refund, reserve and payout charges. This is especially important because the owner has approved no paid service without advance cost disclosure and approval.

## 3. Trusted backend architecture

1. Frontend requests a checkout session for an existing pending order. The backend authenticates the customer and verifies order ownership/status from Supabase.
2. Backend calculates amount and currency from the stored order; never trust amount, currency, seller, commission, or order status supplied by the browser.
3. Backend creates a provider checkout/payment intent with a server-generated idempotency key and stores a pending attempt with provider and order references.
4. Browser is redirected to provider-hosted checkout. A success/cancel redirect is informational only and must never post a payment.
5. Provider sends a webhook to a server endpoint. Endpoint verifies signature over the raw request body using the provider's documented algorithm and secret. Reject invalid signatures, wrong merchant/account, stale events when applicable, wrong currency, wrong amount, unknown references, and mismatched order IDs.
6. Store each provider event ID under a unique constraint before processing. Handle duplicate delivery idempotently; concurrent retries must not create duplicate ledger entries.
7. Lock the target order and payment attempt in a transaction. Confirm order remains payable, provider reference is not bound to another order, and exact amount/currency match. Only then call the restricted payment-posting RPC from the trusted backend.
8. Persist processing outcome and a redacted audit event. Return success to the provider only after durable processing; on transient failure, return retryable response and rely on idempotency.
9. Keep all provider secrets in server-side secret storage. Never expose service_role, webhook secrets, API secrets, or raw signed payloads to the browser, logs, or Git.

## 4. Required payment state machine

- pending: checkout created, no confirmed payment.
- verified: signed provider event validated and payment ledger posted.
- failed/expired: provider confirms failure or expiry; no revenue or seller payable is posted.
- refunded / partially_refunded: only after provider confirms the refund and the refund ledger is posted.

Disallow browser updates to payment/order financial state. Define allowed order transitions explicitly and audit actor, event ID, timestamp and reason. A redirect query parameter or screenshot is never proof of payment.

## 5. Refund and partial-refund requirements

Provider-connected refund execution is not implemented. The owner has approved initial 0% Marketplace commission, proportional Seller NET reversal, deterministic multi-seller Largest Remainder allocation, and full recovery of resulting seller debt from future Seller NET earnings; the Main-schema draft SQL and disposable CI tests cover those rules. Owner-approved eligibility policy: digital products may be requested within 7 calendar days of order date only if no download has occurred; services may be requested before delivery; after download or service completion, a complaint must receive special Admin review rather than automatic eligibility. The branch SQL does not yet enforce durable download/delivery evidence, so the refund flow remains fail-closed until those checks are implemented and tested. Digital entitlement after refund, provider fees, and provider contract details remain implementation/provider gates. After approval, add a trusted backend flow that:

- Allows refund initiation only for an eligible verified payment and only under an approved admin/customer-support policy.
- Uses a server-side refund request with a unique idempotency key; never sends a refund directly from browser code.
- Verifies provider refund response/webhook and links each refund to the original provider payment reference and order.
- Enforces cumulative refunds cannot exceed the captured amount; partial refunds must be supported only if the provider supports them.
- Stores immutable refund attempts/events with unique provider refund/event references, amount, BDT currency, status, reason, actor, and timestamps.
- Posts a balanced reversal journal only after provider-confirmed refund. Reverses the correct payment-clearing, commission and seller-payable allocations; do not mutate or delete original ledger entries.
- Applies the approved Seller Payable debit-balance debt and offsets future Seller NET credits before any further payout request; any write-off or debt forgiveness remains separately controlled.
- Handles duplicate, delayed, out-of-order and failed refund webhooks idempotently.
- Reconciles provider dashboard totals, payment records, refund records, orders and ledger entries daily.

Never mark a payment refunded merely because a refund was requested. Requested, submitted, succeeded, failed and reversed are distinct states.

## 6. Commission and multi-seller accounting

- The initial owner-approved Marketplace commission is **0%**. Under the current order contract, captured BDT gross equals total Seller NET; Marketplace income and retained residual are zero.
- Seller NET is a seller liability, not Marketplace revenue. The field historically named `commission_minor` is semantically Seller NET in branch migration 013 and must not be reinterpreted in Live without a reviewed forward migration.
- For multi-seller orders, allocate Seller NET proportionally to each seller's gross line value and distribute leftover paisa with deterministic Largest Remainder and seller UUID tie-break.
- Compute amounts in integer minor units; reconcile all seller liabilities to captured gross exactly. Do not add shipping, tax, discounts or fees unless separately modeled and owner-approved.
- Do not allow the frontend to submit commission or Seller NET values. Any future commission rate/formula change requires fresh owner approval.

## 7. Payout and settlement requirements

Current Migration 009 records seller requests and a balanced accounting settlement only after Admin independently verifies an external transfer reference. It does not:
- collect or verify bank/MFS destination details,
- call a bank/MFS/provider payout API,
- transfer funds,
- prove recipient identity,
- reconcile a provider payout statement automatically.

Before automating payouts, require provider-supported marketplace payouts, seller KYC/beneficiary verification, encrypted server-side destination storage with restricted access, payout idempotency, approval/dual-control, sanctions/fraud checks where legally required, provider webhook confirmation, failed/reversed payout handling, and bank/provider statement reconciliation. Never store payout credentials in browser-visible profile fields.

## 8. Mandatory staging test matrix

Use provider sandbox and synthetic accounts only:
- Correct signed payment event posts exactly one payment and one balanced journal.
- Invalid signature, altered raw body, wrong merchant, wrong order, wrong amount, wrong currency and unknown reference are rejected.
- Duplicate and concurrent webhook delivery produce exactly one posting.
- Delayed/out-of-order success after cancellation follows an explicitly designed recovery path; it must not silently resurrect an order.
- Failed/expired checkout posts no ledger entries.
- Full refund and supported partial refund post balanced reversal journals exactly once.
- Refund amount over capture, duplicate refund ID, wrong original payment and forged refund event are rejected.
- Chargeback/dispute and provider reversal cases reconcile to a documented suspense/receivable workflow.
- Seller payable, commission, fees, clearing, refunds and payout settlements reconcile by order and by provider statement.
- Cross-customer and cross-seller data access is denied by RLS and API authorization.
- Concurrency tests show no duplicate charges, duplicate ledger posts, over-refunds or over-payout reservations.

## 9. Refund accounting policy gate

See `refund_accounting_policy_gate.md` for owner-approved Seller NET reversal/debt rules and remaining eligibility/entitlement decisions. The Main-schema refund lifecycle draft and disposable runtime tests now exist on branch `fix/seller-payable-net-earnings`; they are not Live migrations and do not connect to a provider.

## 10. Launch blockers

Do not accept live customer funds until:
- Provider and fees are approved in writing.
- Backend checkout and signed webhook verification are deployed.
- Refund/partial-refund and dispute handling are implemented and sandbox-tested.
- Commission and seller liability policy is approved.
- Seller payout process, destination verification and settlement evidence are operational.
- Database Release Gate, role-based tests, concurrency tests, independent security review and external browser tests pass.
- Monitoring, alerts, backup/restore, incident response and reconciliation ownership are documented.
