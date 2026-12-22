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

- Canonical repository migration chain `supabase/migrations/20261220000100_core_marketplace.sql` through migration 016 `20261221081100_product_listing_live_object_guard.sql` (inspect each file). A read-only cross-check of the selected hosted Supabase project's migration history found 16 recorded entries whose SQL bodies matched repository migrations 001–016 byte-for-byte; preserve the existing hosted version identifiers. This does not mean candidate account-lifecycle migrations 002–005 are applied: those four newer files remain unapplied, and the hosted lifecycle table/lease RPCs were absent in the latest read-only schema check.
- `supabase/tests/security_definer_rpc_acl_runtime.sql` — exact `regprocedure` allowlists for 16 authenticated browser RPCs and two service-role-only backend RPCs, plus PUBLIC/anon/authenticated/service_role exposure checks and fixed `search_path` checks.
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


## Account lifecycle and deletion Worker review scope — PR #66 candidate (2026-12-22)

**Status: candidate code only; independent review and release approval are still outstanding.** The following material was prepared by the implementer to make an independent review reproducible. It is not a sign-off.

Candidate implementation/code head for independent review: `f874f785f344e53f7e2247756e6cdbce1bb0c059`. Review the latest PR head and all subsequent documentation changes before signing off. (branch `test/account-deletion-finalization-retry-2026-12-22`). Re-check the current PR head before reviewing; later commits require review against their exact SHA.

### Required source set

- `supabase/migrations/20261222000100_account_lifecycle_controls.sql`
- `supabase/migrations/20261222000200_account_deletion_worker_lease.sql`
- `supabase/migrations/20261222000300_client_table_privilege_hardening.sql`
- `supabase/migrations/20261222000400_account_lifecycle_worker_token_privacy.sql`
- `supabase/migrations/20261222000500_account_lifecycle_client_write_privileges.sql`
- `supabase/functions/process-account-deletion/index.ts`
- `supabase/tests/account_lifecycle_runtime.sql`
- `supabase/tests/account_deletion_worker_lease_renewal_runtime.sql`
- `supabase/tests/account_lifecycle_worker_token_privacy_runtime.sql`
- `supabase/tests/account_lifecycle_client_write_privileges_runtime.sql`
- `supabase/tests/client_table_privilege_hardening_runtime.sql`
- `supabase/tests/security_definer_rpc_acl_runtime.sql`
- `scripts/test-account-deletion-worker-lease.sh`
- `scripts/check-account-lifecycle-controls.js`

### Security invariants to independently prove

1. **Request authority and timing**
   - Public customers may request deletion only for their own account; they cannot set approval, reviewer, schedule, completion, worker token or status fields.
   - Only an active Admin can approve/reject; the review RPC checks the caller identity/role and records the reviewer.
   - The 30-day cooling-off deadline is set by the database, not client input.
   - Both a fresh claim and a reclaim of a `processing` request require `scheduled_for <= now()`; the prepare RPC independently repeats that check. Test null, future, boundary and elapsed timestamps.

2. **Worker lease and concurrency**
   - Claim is atomic under concurrent workers; only one valid token owns a request.
   - A token cannot renew, prepare or complete after expiry or after another worker reclaims the request.
   - Renewal cannot resurrect an expired lease. Confirm transaction/row-lock semantics and behavior during slow Storage/Auth calls.
   - A worker must stop before further destructive operations when it detects lease loss. Review the timing window between the last lease check and each external destructive call.

3. **Data and financial obligations**
   - Deletion is blocked if required refund schema is missing or cannot be queried; absence of a table is not evidence of no obligations.
   - Open customer/seller orders, payout requests, non-zero Seller Payable balances and open refund requests block deletion.
   - Verify how negative Seller Payable debt is handled and ensure deletion cannot erase an unpaid seller debt or accounting evidence.
   - Confirm settled item-level refunds revoke only the refunded product entitlement; other products in the same order retain entitlement.
   - Confirm private files still required by paid buyers are retained, while eligible seller-only files are removed.

4. **Two-phase deletion and retries**
   - Prepare deactivates the profile, archives listings, redacts permitted seller identity fields and checks obligations in one transaction; any blocker rolls back all preparation changes.
   - Storage object deletion, Auth soft deletion and database finalization have explicit retry behavior after partial failure.
   - Auth lookup errors and ambiguous empty successful responses fail closed; only explicit not-found/already-deleted states are treated as absent.
   - Finalization requires the current unexpired token and is idempotent or safely retryable after partial external success.
   - Verify that product-file metadata is removed only for objects actually selected for deletion and that retained paid-buyer objects remain addressable.

5. **Privilege and privacy boundaries**
   - Worker RPCs are service-role-only, SECURITY INVOKER, use a pinned empty `search_path`, and reject ordinary authenticated/anon callers.
   - Browser clients cannot read or write worker claim tokens or lease expiry. Lifecycle clients receive only column-level INSERT fields and status-only UPDATE; Admin browser sessions cannot directly update lifecycle rows and must use the authorization-checked RPC. Safe account history columns remain readable under owner/Admin RLS.
   - Column-level grants on profiles, payment records, seller applications, orders/order_items and product_files match every frontend query and do not expose provider references or permit client-side financial writes.
   - Review the SECURITY DEFINER Admin review RPC's owner, pinned search path, auth.uid() behavior, `is_admin()` implementation and table privileges after the column-level SELECT revocation.

### Disposable CI evidence — not hosted acceptance

On the current documentation candidate head `37a26ba3bab6029aecc107e4c2b2253333855edd`, Quality run [51122680125](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51122680125) passed static checks, full-schema PostgreSQL release gate, desktop/mobile browser smoke, Seller NET payable PostgreSQL, payout maker-checker PostgreSQL and staging payout/refund concurrency. Combined run [51122680131](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51122680131) passed the combined delivery/refund PostgreSQL gate. The migration-release-gate job intentionally remains blocked because candidate migrations 002–005 are not independently reviewed and hosted migration history/schema must be reconciled before apply. These results validate this exact documentation head; they do not provide independent human review or hosted/live acceptance.

These are disposable PostgreSQL tests and local browser smoke only. They do not establish hosted Supabase Auth/Storage behavior, actual object deletion, email delivery, live user lifecycle, or deployed browser acceptance.

### Reviewer-specific release decision

The reviewer must independently inspect all five migrations and the Worker source, execute adversarial tests on an isolated Supabase environment with synthetic JWTs and real private Storage API objects, and record every finding against the exact reviewed SHA. The reviewer must explicitly evaluate the destructive-operation race window and recovery after each partial-failure point.

- [ ] Fresh claim rejects a future/missing schedule.
- [ ] Expired processing lease cannot be reclaimed before the cooling-off deadline.
- [ ] Prepare rejects future/missing schedule even with a valid worker token.
- [ ] Concurrent claims yield one owner only.
- [ ] Stale/expired token cannot renew, prepare or complete.
- [ ] Missing refund schema / query failure blocks deletion.
- [ ] Open financial/order/refund blockers prevent anonymization and Storage/Auth deletion.
- [ ] Paid-buyer entitlements and retained objects survive seller deletion.
- [ ] Storage/Auth partial failures recover safely on retry.
- [ ] Browser roles cannot read or write lease tokens/expiry, cannot directly update lifecycle rows as Admin, and can only cancel their own pending deletion.
- [ ] Admin lifecycle decisions use the authorization-checked RPC; no direct table UPDATE policy remains.
- [ ] Admin review RPC remains callable only by active Admins after privacy grants.
- [ ] Hosted Auth and real Storage API tests pass in an isolated non-production project.

Reviewer result: [ ] Approved  [ ] Approved after remediation  [ ] Rejected / blocked

Reviewer name / organization: ____________________
Reviewed exact commit SHA: ____________________
Date: ____________________
Report URL and findings: ____________________

**Do not add candidate migrations 002–005 to the reviewed-migration allowlist based on this implementer-prepared checklist. Only the independent reviewer may supply the required sign-off.**


### Additional client-write hardening — Migration 005

Migration `20261222000500_account_lifecycle_client_write_privileges.sql` closes a separate privilege gap discovered during implementer review:

- Authenticated clients no longer hold table-wide INSERT or UPDATE on `account_lifecycle_requests`.
- INSERT is limited to request fields needed by owner requests and the audited Admin status-change RPC; worker token and lease expiry cannot be supplied by browser clients.
- UPDATE is limited to `status` for the owner-cancellation path; RLS and the lifecycle trigger continue to enforce owner, request type and allowed transition.
- The broad Admin direct-update RLS policy is removed. Admin review and status changes use the authorization-checked RPCs.
- A dedicated disposable PostgreSQL regression checks table-level grants, per-column grants, worker-token/expiry write denial and removal of the direct Admin update policy.

This is a candidate migration and must be independently reviewed with migrations 002–005. Its passing disposable test does not authorize hosted application.


### Test assertion hardening — Admin direct-write regression

The Admin direct-update runtime assertion now switches to the service-role test context before inspecting the persisted fixture. This prevents an RLS-filtered empty result from becoming SQL NULL and accidentally passing a `<>` comparison. The regression requires the original `requested` status row to exist after the Admin browser update attempt. This is a test-only correction; no application grants or RLS policies were weakened.


### Hosted Supabase advisor and catalog snapshot — 2026-12-22 (read-only)

Project `sgtxegownblxckdxlmbs` was `ACTIVE_HEALTHY` at inspection. The recorded migration history still contains 16 entries; the five account-lifecycle candidate files 001–005 are not applied. The lifecycle table and lease-aware worker RPC signatures remain absent. No hosted mutation was performed.

- All 14 inspected ordinary tables in the exposed `public` schema have RLS enabled. The snapshot does not establish that every policy is correct; inspect the exact policies and grants in the independent review.
- The Supabase Security Advisor reports 14 `authenticated_security_definer_function_executable` warnings. Catalog inspection found 18 public SECURITY DEFINER functions: all had `search_path=""`, none were executable by `anon`, 14 were intentionally callable by `authenticated`, and four were backend/trigger-only from the authenticated role's perspective. The current hosted ACL also explicitly grants `service_role` EXECUTE on these functions. These findings are not automatically a vulnerability, but the independent reviewer must verify every function body, authorization guard, owner, call graph and least-privilege service-role grant. The Advisor warning must not be dismissed without that review.
- Security Advisor health returned no health lints.
- Performance Advisor reported 17 foreign keys without covering indexes and 8 indexes unused at snapshot time. No indexes were added or removed: unused-index telemetry on a young/low-traffic project is not sufficient evidence to drop indexes, and adding indexes requires workload/plan review plus an approved migration.

Remediation reference for the authenticated SECURITY DEFINER Advisor finding: https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable

Reviewer must compare this hosted snapshot to the exact candidate source and record any differences. This read-only snapshot is not independent sign-off or permission to apply candidate migrations.


### CI parity correction — Supabase function default privileges

A read-only catalog comparison found that the hosted Supabase project's `ALTER DEFAULT PRIVILEGES` for `postgres` in `public` grants function EXECUTE to `anon`, `authenticated` and `service_role`. Existing migrations correctly revoke PUBLIC/anon and explicitly grant authenticated only to intended browser RPCs, but the trusted `service_role` grant remains on public functions. The disposable CI bootstrap previously omitted this platform default, so its SECURITY DEFINER ACL regression incorrectly expected `service_role` to lack EXECUTE on browser RPCs and did not model the hosted ACL shape.

The test fixture now mirrors the hosted `service_role` function default. The ACL regression continues to reject PUBLIC/anon and unexpected authenticated execution, requires the intended browser RPC allowlist, and treats `service_role` as a trusted server-side role. This is CI fixture/test parity only; it does not alter hosted grants, application migrations, or production privileges. The independent reviewer must still verify the service-role key boundary and each SECURITY DEFINER function's internal authorization.


## Current PR #66 evidence — 2026-12-23

- Current code/test head before this addendum: `80de4571d1f1f8545ee5f481a61f47daf7dbf831`. Quality run [51140292429](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51140292429) completed with all seven jobs passing, including full-schema PostgreSQL, account-lifecycle and worker-lease regressions, SECURITY DEFINER ACL/search_path checks, Seller NET, payout maker-checker, migration inventory, static checks and desktop/mobile browser smoke. Combined run [51140292423](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51140292423) passed the combined delivery/refund runtime gate.
- The migration inventory check verifies that the active `supabase/migrations` directory matches an expected 20-file list and that SQL dollar-quote delimiters are balanced. A green result is **not** an independent security review, approval to apply migrations, or proof that hosted migration history/schema matches the branch. The independent reviewer gate remains blocked until a qualified reviewer signs the exact current commit.
- In this PR branch, lifecycle migrations `20261222000100`, `20261222000200`, `20261222000400` and `20261222000500` are in the active migration directory; `20261222000300_client_table_privilege_hardening.sql` is parked under `supabase/ops/drafts/` as a draft and is not in the active migration chain. Review the exact branch files and do not infer approval from the inventory allowlist.
- PR #66 remains Draft/Open and unmerged. No independent review submissions or inline review threads are recorded. No hosted migration, live database change, deployment or production user deletion was performed by these CI runs.
- The last recorded read-only hosted cross-check documented elsewhere in this pack found the hosted migration history at 16 entries and the lifecycle table/worker RPCs absent. That is a historical snapshot, not a fresh 2026-12-23 hosted query; reconcile the actual hosted project immediately before any release decision.


### Implementer source review — lifecycle Admin SECURITY DEFINER RPC (PR #66 candidate)

Exact source reviewed: `supabase/migrations/20261222000400_account_lifecycle_worker_token_privacy.sql`, function `public.admin_review_account_lifecycle_request(uuid,text,text)`. This is candidate-branch static review only, not independent approval and not evidence that the migration exists on Live.

| Review area | Source observation | Remaining proof |
|---|---|---|
| Execution boundary | Function is explicitly `SECURITY DEFINER`, pins `search_path = ''`, revokes EXECUTE from `PUBLIC` and `anon`, and grants EXECUTE to `authenticated`. | Confirm deployed function owner is the intended trusted migration owner and verify effective ACLs on the isolated Supabase target. |
| Caller identity | Rejects null `auth.uid()` and requires `public.is_admin()` before reading or changing a request. | Exercise real JWTs for active Admin, inactive Admin, customer, seller and anon; inspect the exact `is_admin()` implementation and its owner/ACL in the target environment. |
| Request selection | Selects only `reactivation` or `deletion` rows still in `requested` state, locks the selected row `FOR UPDATE`, and raises if no row matches. | Verify RLS/table-owner behavior and concurrent Admin decisions with real concurrent sessions. |
| Decision validation | Accepts only `approve` / `reject`; requires a trimmed reason of 5–500 characters. | Add/retain adversarial tests for null, whitespace-only, too-short, too-long and invalid decisions. |
| Audit trail | Writes `admin_note`, `reviewed_by = auth.uid()`, and `reviewed_at = now()` for both approval and rejection. | Verify audit fields are immutable to browser roles and correct under concurrent review. |
| Reactivation safety | Before approval, rejects if the same user has a deletion request in `approved`, `processing`, or `completed` state. | Test race between reactivation approval and deletion approval/claim; verify the unique-open-request index and locking prevent conflicting transitions. |
| Deletion timing | Approval sets `scheduled_for = now() + interval '30 days'`; the Worker claim and prepare functions independently enforce the schedule. | Real JWT/Admin workflow and boundary tests remain required; no hosted lifecycle migration is applied. |

**Inventory correction:** the canonical Live Marketplace review remains a 14-authenticated-RPC snapshot. The disposable full-schema ACL allowlist on this candidate branch contains 16 authenticated-callable SECURITY DEFINER RPCs: the 14-function base inventory plus the delivery-evidence draft RPC `seller_record_service_event(...)` and this lifecycle Admin review RPC. The latter two are candidate/disposable-schema additions, not evidence of Live deployment. The ACL regression explicitly includes the lifecycle function and verifies pinned empty search_path, authenticated EXECUTE, and no PUBLIC/anon EXECUTE; its separate token-privacy test checks the function's SECURITY DEFINER setting and grant boundary. These structural tests do not prove role behavior with real JWTs.

**Implementer conclusion:** source-level authorization and state-transition guards are present. No definite exploitable bypass was established by this static inspection. Independent review must still verify function ownership, the `is_admin()` helper call graph, active/inactive role behavior, real JWT grants, concurrent decisions and the exact target catalog. Do not mark this RPC independently reviewed or release-ready.
