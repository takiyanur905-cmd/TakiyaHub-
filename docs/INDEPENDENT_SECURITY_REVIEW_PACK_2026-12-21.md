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


## Read-only hosted parity findings — 2026-12-23

The following checks were read-only against the canonical hosted Supabase project. They are evidence for an independent reviewer, not a sign-off by the implementer.

### Hosted migration inventory and RPC ACL

- Supabase migration history currently returns 33 versions, matching the 33 migration filenames in the repository. This confirms version/name inventory only; it does not prove that the SQL body currently in Git is byte-for-byte identical to the body originally applied.
- The live catalog contains 23 public SECURITY DEFINER functions. All inspected functions pin an empty `search_path`. Fourteen are intentionally executable by `authenticated`; none of those 14 are executable by `anon` or `service_role`. The trusted payment-posting RPC remains service-role-only. This is a useful live ACL snapshot, not an independent review of the function bodies.
- The live authenticated RPC set includes `admin_review_account_lifecycle_request(uuid,text,text)` and `cancel_account_deletion(uuid)`. The previous repository ACL runtime allowlist did not match that final hosted set: it included the revoked digital-entitlement helpers and a draft seller event RPC, while omitting the two lifecycle RPCs. The follow-up branch updates the allowlist and runs the final migrations before the ACL tests.
- Hosted product privileges are column-scoped: authenticated users have no table-wide INSERT or UPDATE; seller-owned listing fields have the required INSERT/UPDATE privileges; `seller_id` and `published_at` cannot be client-updated or client-inserted. The follow-up branch restores the direct seller-submission positive/negative RLS regression that existed in PR #61.

### Account-deletion worker migration drift — release blocker

- Hosted migration history records version `20261223082000` (`account_deletion_worker_atomic_lease`), but the live catalog does not contain `public.account_deletion_worker_claims` or the two-argument lease-aware `prepare_account_deletion(uuid,uuid)` / `complete_account_deletion(uuid,uuid)` RPCs.
- The live catalog still exposes the legacy single-argument `prepare_account_deletion(uuid)` and `complete_account_deletion(uuid)` signatures. The current repository migration with version `20261223082000` and the current Edge Worker source expect the separate atomic lease table and token-checked two-argument RPCs.
- No Supabase Edge Functions are currently deployed in the project. Therefore the current repository worker implementation is not live, and account-deletion finalization must not be treated as operational.
- Do not edit or delete the recorded migration-history row, and do not replay the old version. A forward reconciliation SQL draft is added under `supabase/ops/drafts/20261223110000_reconcile_account_deletion_worker_atomic_lease.sql.draft`; CI applies it only to disposable PostgreSQL and runs the existing atomic-lease runtime suite. It has not been applied to hosted Supabase.
- The Quality workflow is also updated to apply migrations 026–031 before final RPC ACL tests; previously those final hardening migrations were absent from the full-schema sequence before the ACL check.

### Independent-review and release decision

- No independent external reviewer has signed this pack. The implementer cannot self-certify the independent review requirement.
- Hosted lease reconciliation, Edge Function deployment and verification, real Auth/Storage/browser tests, backup/restore, and independent security/accounting review remain outstanding.
- **Security/transaction Release Gate remains BLOCKED.** Do not enable payment acceptance, refunds, payouts, or digital-file delivery based on green CI alone.


### Follow-up finding — Admin account status RPC under final Profile RLS

The first full-schema run with migrations 026–031 applied before lifecycle tests exposed a real failure: `admin_set_account_status(uuid,boolean,text)` still ran as SECURITY INVOKER and its `SELECT ... FOR UPDATE` on another user's profile was filtered by the final self-only Profile UPDATE policy, producing a false `Target account not found`. A forward-only SECURITY DEFINER draft now preserves the current-active-Admin check, serializes changes, preserves the last-active-Admin invariant, pins an empty `search_path`, and grants EXECUTE only to authenticated callers. A dedicated ACL/non-Admin denial test is added. The draft is applied only to disposable CI; hosted schema remains unchanged pending independent review and approval.
