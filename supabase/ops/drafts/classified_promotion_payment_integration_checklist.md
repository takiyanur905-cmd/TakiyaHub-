# Classified promotion payment integration — pre-release checklist

## Current state
- Basic classified listing submission and Admin moderation remain separate from paid promotion.
- Two plan records are seeded with a zero BDT price and `is_active=false`: Featured (7 days) and Urgent (7 days).
- Admin can configure a plan price and active status through the Admin-only RPC.
- A promotion order snapshots the plan label, duration, BDT amount and currency. Repeated pending requests are idempotent.
- The browser cannot write order status, provider references or payment evidence.
- Payment confirmation is restricted to `service_role`; the public catalog exposes only active promotion metadata.
- Both `CLASSIFIED_PROMOTION_PURCHASE_ENABLED` and `CLASSIFIED_PAYMENT_GATEWAY_ENABLED` remain false. No payment provider is connected and no payment can be initiated.

## Before connecting a provider
1. Select a Bangladesh-appropriate provider and obtain the owner's explicit approval for account creation, fees, settlement and refund terms.
2. Implement a provider-specific Edge Function that verifies webhook signature against the raw request body, timestamp/freshness, merchant account, event type and provider reference before calling `record_classified_promotion_payment`.
3. Bind the provider amount and currency to the immutable order snapshot; reject underpayment, overpayment, currency mismatch, unknown merchant references and replayed events.
4. Enforce provider event idempotency and unique provider references; test duplicate, delayed, out-of-order and concurrent webhook deliveries.
5. Reconcile provider settlement reports against active promotion orders and record reversals/refunds without allowing the client to alter payment status.
6. Add a tested cancellation/refund workflow and expiry job before enabling renewals or refunds.
7. Run isolated non-production end-to-end tests with provider sandbox credentials; do not use production credentials in CI.
8. Obtain independent security review and separate explicit approval before enabling either feature flag or deploying.

## Release boundary
The database RPC is only a trusted server-side recording boundary. It does not verify a provider signature itself. Never call it directly from the browser or treat a client redirect/screenshot as proof of payment. A paid promotion must not activate until a provider-specific webhook has been authenticated and reconciled.
