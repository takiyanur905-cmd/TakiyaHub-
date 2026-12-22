# TakiyaHub — live setup and release status

**Status checked:** 2026-12-23  
**Website:** https://takiyanur905-cmd.github.io/TakiyaHub-/  
**Database:** canonical TakiyaHub Supabase project `sgtxegownblxckdxlmbs` (Postgres 17, ap-southeast-1).  
**Release state:** Website deployed; real-money transactions and digital-file transfer remain blocked pending additional acceptance gates.

## Canonical project and migration state

- The frontend configuration selects the canonical TakiyaHub project `sgtxegownblxckdxlmbs`.
- The Live project was verified ACTIVE_HEALTHY and contains Marketplace migrations 001–019.
- The last three migration files use the exact version IDs recorded by Supabase: `20261222203109`, `20261222203112`, and `20261222203114`. Keep these filenames unchanged.
- Historical project refs `botosranvfrifjfudbtc` and `gfayftyjrbpxnajxtcve` are not the canonical TakiyaHub deployment target.

## Implemented

- Bengali-first catalog, search/filter/sort, cart, customer profile/order history, seller application and workspace, Admin moderation, account lifecycle, payout request/review UI, and Help Centre.
- RLS, order and ledger schema, Seller NET accounting, seller payout maker-checker, private-file metadata controls, account lifecycle, and least-privilege client grants.
- PR #68 merged; exact-main CI passed; GitHub Pages deployment succeeded.
- Live least-privilege grant/RLS checks passed after migrations 017–019.

## Required security boundaries

- Never put a Supabase service-role key, database password, SMTP password, payment secret, or webhook secret in GitHub or browser code.
- The browser may use only the public anon/publishable key.
- SECURITY DEFINER RPCs have been reviewed individually. Supabase Security Advisor still reports 14 authenticated-callable SECURITY DEFINER functions; these are intentional authenticated application RPC entry points and must not be indiscriminately revoked.
- Public customer signup is open. Seller/Admin privileges remain authorization-controlled.

## Payments, refunds, and seller payouts

- No payment gateway is selected or active.
- Order creation is not payment confirmation.
- No webhook signature verification or provider reconciliation is configured.
- A payout UI action that records a transfer reference does not send money.
- Do not accept customer funds or mark a seller payout paid until an approved provider/process, proof validation, maker-checker controls, reconciliation, and tests exist.
- Initial Marketplace commission is 0%; Seller NET is seller payable, not Marketplace income.

## Digital product delivery

The product file delivery flow remains fail-closed. Before enabling it, verify private buckets, seller-only upload, server-side content-signature validation, size/MIME limits, customer entitlement, item-level refund revocation, signed URL expiry, and cross-customer denial using controlled hosted tests.

## Remaining release gates

- Hosted Auth lifecycle, email confirmation/recovery, and role isolation tested with controlled synthetic accounts.
- Private Storage API and byte-signature validation tested end-to-end.
- Deployed desktop/mobile browser journeys tested in clean browsers.
- Provider eligibility, contract/fees, sandbox webhook/payment/refund/dispute/payout/reconciliation.
- Full encrypted off-site backup and verified restore.
- Independent security/accounting review, monitoring, incident response, rollback, and legal/privacy/consumer/tax review.

This document is a live release status reference. It does not authorize enabling real funds, provider connections, refund completion, payout transfers, or digital-file delivery.
