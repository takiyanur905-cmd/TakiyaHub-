# Independent security and accounting review pack — TakiyaHub

Status: **Prepared for an independent reviewer; no independent review has yet been performed.**

This pack is intended for a qualified reviewer who is not the implementer. It is not a self-certification and does not authorize production changes.

## Review scope

1. **Identity and Auth**
   - Public signup creates only an active customer profile.
   - Client-controlled user metadata cannot grant seller/admin roles.
   - Login, logout, recovery, token refresh, banned/inactive account behavior and session revocation.
   - Verify actual JWT claims for anon, customer, seller A/B, inactive seller, admin A/B, wrong-role and stale-token scenarios.

2. **RLS and API authorization**
   - Review every exposed table, view, policy, grant, trigger and RPC.
   - Review all public SECURITY DEFINER functions, helper-function call graph, fixed `search_path`, owner privileges and inherited PUBLIC/anon EXECUTE.
   - Test cross-customer order/refund/payment access, cross-seller product/file/order access, profile role escalation, inactive account behavior and admin maker-checker separation.
   - Confirm views do not bypass RLS unexpectedly and every UPDATE policy has both USING and WITH CHECK.

3. **Storage**
   - Verify both buckets are private.
   - Test owner upload, owner replacement/delete, cross-owner denial, admin review access, buyer entitlement, revoked entitlement, invalid object path and signed URL expiration.
   - Reject MIME spoofing, file extension spoofing, HTML/script payloads, oversized objects and content whose detected signature disagrees with declared MIME.
   - Confirm no public URL or permanent signed URL is emitted.

4. **Accounting, payments, refunds and payouts**
   - Independently recompute 0% commission Seller NET, proportional multi-seller allocation and Largest Remainder.
   - Verify every posting/reversal journal balances and Seller NET is a liability, not platform income.
   - Test refund reservation, cumulative caps, concurrent completion, provider idempotency, partial refund deltas and debt recovery after payout.
   - Verify payment posting is service-role-only and cannot be reached from browser routes.
   - Confirm payout settlement only records a transfer already independently verified; it does not initiate a transfer.
   - Review provider webhook signature verification, replay, duplicate/out-of-order events, wrong merchant/order/amount/currency and chargeback paths.

## Artifacts to inspect

- `supabase/migrations/20261220000100_core_marketplace.sql` through `20261221000100_seller_net_payable_accounting.sql`
- `supabase/ops/drafts/main_schema_refund_lifecycle_2026-12-21.sql`
- `supabase/ops/drafts/product_storage_mime_allowlist_2026-12-21.sql`
- `supabase/tests/main_schema_core_rls_rpc_runtime.sql`
- `supabase/tests/main_schema_refund_lifecycle_runtime.sql`
- `supabase/tests/product_storage_mime_allowlist_runtime.sql`
- `supabase/tests/full_schema_ci_bootstrap.sql`
- `docs/PRIMARY_MARKETPLACE_SECURITY_DEFINER_REVIEW_2026-12-21.md`
- `supabase/ops/payment_refund_integration_spec.md`
- `supabase/ops/refund_accounting_policy_gate.md`
- CI workflow `.github/workflows/quality.yml`

## Required evidence and sign-off

The reviewer must run tests using real disposable Supabase Auth JWTs and Storage API operations, not only PostgreSQL stubs. They must record:

- Reviewer name, organization/qualification, date and exact commit SHA.
- Exact Supabase project/environment and migration version tested (never production unless separately approved).
- Test identities/roles used (synthetic only; no secrets in report).
- Commands, logs, positive/negative outcomes and reproducible failure evidence.
- Findings classified Critical/High/Medium/Low, affected objects/functions and exploitability.
- Remediation commit SHA and retest evidence for every Critical/High finding.
- Independent accounting reconciliation sign-off for payment, Seller NET, refund and payout ledgers.

Reviewer result:
- [ ] Approved without findings
- [ ] Approved after remediation and retest
- [ ] Rejected / release blocked

Reviewer: ____________________
Organization: ____________________
Date: ____________________
Commit SHA reviewed: ____________________
Findings/report URL: ____________________

## Release rule

Until an independent reviewer completes and signs this pack, the Independent Security/Accounting Release Gate remains **BLOCKED**. The implementer must not mark their own work as independently reviewed.
