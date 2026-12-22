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

- Canonical migration chain `supabase/migrations/20261220000100_core_marketplace.sql` through migration 016 `20261221081100_product_listing_live_object_guard.sql` (inspect each file; 015 and 016 are branch-only and are not applied to primary Live).
- `supabase/tests/security_definer_rpc_acl_runtime.sql` — exact `regprocedure` allowlists for 15 authenticated browser RPCs and two service-role-only backend RPCs, plus PUBLIC/anon/authenticated/service_role exposure checks and fixed `search_path` checks.
- `supabase/tests/main_schema_core_rls_rpc_runtime.sql` — hostile user metadata, cross-account RLS, profile role escalation, inactive-account and stale-admin-token authorization regressions.
- `supabase/tests/main_schema_refund_lifecycle_runtime.sql` and `supabase/tests/refund_item_allocation_contract.sql` — disposable refund/accounting contracts; refund completion remains disabled.
- `supabase/tests/product_storage_mime_allowlist_runtime.sql` and `supabase/tests/product_storage_access_runtime.sql` — MIME metadata, private bucket and buyer/seller isolation checks using disposable Storage catalog stubs (not real HTTP/file-byte validation).
- `supabase/tests/seller_application_evidence_rls_runtime.sql` and `supabase/tests/release_gate_assertions.sql` — evidence ownership and release assertions.
- `supabase/ops/drafts/combined_delivery_refund_request_review_2026-12-21.sql` and `supabase/ops/drafts/delivery_evidence_eligibility_2026-12-21.sql` — review drafts only; do not apply to Live.
- `docs/PRIMARY_MARKETPLACE_SECURITY_DEFINER_REVIEW_2026-12-21.md`, `docs/ADMIN_RPC_SECURITY_REVIEW_2026-12-21.md`, and `docs/STAGING_SECURITY_DEFINER_RPC_AUTHORIZATION_MATRIX_2026-12-21.md`.
- `docs/CURRENT_LIVE_RELEASE_STATUS_2026-12-21.md` and `supabase/ops/release_runbook.md` — environment/migration status and safe execution boundaries.
- `supabase/ops/payment_refund_integration_spec.md` and `supabase/ops/refund_accounting_policy_gate.md`.
- CI workflows `.github/workflows/quality.yml` and `.github/workflows/combined-refund-delivery.yml`.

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


## Latest branch evidence and review limitations (2026-12-21)

The latest fully green application-code regression baseline before the current documentation-only refresh is commit `406066d1aa0545f7d79a5b07f1a36a4cdbf7d481`: Quality run [50788928150](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50788928150) passed all seven jobs and Combined run [50788928467](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50788928467) passed. The documentation refresh commit `d09fe8d9d814a54a9d5f1be11685a8ade273520e` also passed Quality [50789607070](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50789607070) and Combined [50789607182](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50789607182). Newer documentation-only commits are subject to their own CI; do not treat earlier results as validation of a later commit SHA.

Disposable CI PostgreSQL creates Auth/Storage catalog stubs. Browser smoke uses mocked Supabase Auth and local serving. These checks do not substitute for real hosted JWT/session, Auth email, Storage HTTP/file-byte signature, deployed-domain browser, provider sandbox, backup/restore, or independent reviewer evidence. No reviewer has signed this pack. No live test users, provider, real Storage objects, or production migrations 015–016 have been created/applied by this work.


## Product submission INSERT privilege review — PR #61 (2026-12-23)

### Finding and source evidence
- The browser `submitProduct()` path in `app.js` performs a direct `products.insert(payload)` after checking the signed-in profile is an active seller. Its payload is limited to `seller_id,title,slug,summary,description,category,price_minor,delivery_type,status`; digital-file delivery is currently rejected by the UI.
- The current core migration grants authenticated users SELECT on `public.products`, but not INSERT. The existing `products_seller_insert` RLS policy permits only the caller's own product, only in `draft` or `pending_review`, and only when the caller's profile is an active seller. RLS does not grant the SQL INSERT privilege, so the browser flow lacks the required table/column privilege even though its row policy exists.
- A table-wide INSERT grant would be broader than necessary: the table also contains server-managed `id,currency,rejection_note,published_at,created_at,updated_at` columns. The first draft used a broad table INSERT grant; this review identified and corrected that excess.

### Corrected least-privilege draft
- The PR #61 draft now grants INSERT only on the nine columns actually sent by `submitProduct()`.
- It does not grant UPDATE, and does not grant INSERT on the generated ID, currency, moderation note, publication timestamp, or server timestamps.
- Runtime assertions check each required column privilege, reject table-wide INSERT and server-managed column privileges, and exercise an actual denied attempt to supply `published_at`.
- Existing positive and negative RLS cases remain: active seller own pending-review listing succeeds; customer, inactive seller, cross-owner, and seller-supplied published status are rejected.

### Residual risks / release limits
- This is a source-level review and disposable-CI proposal, not independent reviewer sign-off. CI results for the corrected head must be read from that exact commit.
- The draft SQL lives under `supabase/ops/drafts/`; it is not an active migration and has not changed hosted Supabase privileges.
- Before any production grant is considered, an independent reviewer must confirm the browser payload, all product INSERT paths, deployed JWT grants, and that no other legitimate client insert column is needed.
- The CI fixture does not prove the real hosted project currently has the same grants/RLS or that the live browser submission works. No migration, merge, or deployment is authorized by this review.

