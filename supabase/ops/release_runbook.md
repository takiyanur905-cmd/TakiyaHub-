# TakiyaHub staging and production release runbook

Fail-closed operational checklist. A green CI run is not production approval.

> **Canonical project reconciliation (2026-12-22):** Main browser configuration now selects project `sgtxegownblxckdxlmbs`. The older migration inventory for `botosranvfrifjfudbtc` is historical evidence for that different project only and must not be applied to, or assumed to describe, the selected project. See `docs/CANONICAL_PROJECT_RECONCILIATION_2026-12-22.md`. Until a read-only schema/migration crosswalk is complete, treat the selected project's schema state as **unknown** and do not apply migrations.

## 0. Safety boundaries
- Current Main browser-config project: `sgtxegownblxckdxlmbs`; its migration history and schema have not yet been reconciled.
- Historical project `botosranvfrifjfudbtc` had Marketplace migrations 001–014 in the 2026-12-21 inventory. That historical fact is not transferable to the selected project.
- Main migrations 015–019 are not applied to Live; this includes the private-object guards (015–016), account lifecycle controls (017), client table privilege hardening (018), and seller product write grants (019). The refund lifecycle remains a separate draft and is not approved for Live.
- Legacy project `gfayftyjrbpxnajxtcve` is a different schema generation and is not a valid staging target. Do not reset, rename, or repurpose it.
- No production DDL, deployment, Auth-user creation/email, paid resource, provider connection, real funds, refund completion, payout execution, or digital-file transfer without separate explicit approval.
- Never expose a service-role key in browser code, `config.js`, chat, GitHub, or public logs.
- Stop on the first SQL/test error. Never skip migrations or mark them applied manually.

## 1. Repository and CI preflight
1. Record the exact Main commit SHA and verify CI for that SHA.
2. Inspect all job results and record workflow URL, SHA, and outcomes.
3. Disposable PostgreSQL tests and mocked local browser smoke do not prove hosted Auth/email/JWT, real Storage API behavior, deployed-domain behavior, provider transactions, backup restore, or independent review.

Evidence recorded 2026-12-21:
- PR #4 merged to Main as `b9adac7cb26389e5362400e8e2f8176ba4321af5`; Main push workflow #1563 passed 7/7 jobs.
- PR #6 remains Draft/Open and unmerged; its recorded CI passed 8/8 checks.
- A general “continue” instruction is not permission to merge a draft PR or change production.

## 2. Staging project
1. Obtain explicit approval and advance cost disclosure before creating or selecting a hosted staging resource.
2. Verify project ref, region, plan, ownership, and non-production purpose.
3. Take a recoverable staging backup and verify restore before applying migrations.
4. Apply the exact reviewed active Marketplace migration chain from `supabase/migrations/` in filename order to the dedicated staging project. The current work branch contains migrations 001–019; verify the exact release-branch inventory, migration checksums, and CI release-gate output first.
5. Exclude `supabase/legacy_migrations/`.
6. Stop on the first error; do not continue against a partially migrated database.
7. Verify migration history, schema, constraints, indexes, functions, grants, RLS policies, and private Storage buckets.
8. Configure frontend only with the matching public project URL and anon/publishable key.

## 3. Auth and first administrator
1. Do not create Auth users or send emails until the authorized synthetic-account workflow is approved.
2. Confirm exact Auth UUID/email from the staging Auth record.
3. Review `supabase/ops/bootstrap_first_admin.template.sql`; substitute placeholders only in a trusted SQL session and execute once using the approved database-owner role.
4. Verify the intended Admin account is active and no unintended Admin exists.
5. Test real signup, confirmation email, login, logout, session refresh, password recovery email/completion, and customer/seller/admin role isolation.
6. Record evidence without passwords, tokens, secrets, or personal data.

## 4. Hosted application and accounting tests
Use separate authorized synthetic customer, seller, and admin accounts. Test:
- Customer profile lifecycle, catalog, database-priced order creation, unpaid cancellation, and entitlement authorization.
- Seller application/approval, product metadata, own order-item visibility, payable summary, payout bounds, one-open-request rule, and pending cancellation.
- Admin moderation, order status/audit, payout approval/rejection, and settlement recording only after independent external-transfer verification.
- Cross-account denial for customer/admin data and seller-to-seller orders/files/payout requests.
- Balanced journals; 0% initial commission; Seller NET as seller payable; proportional multi-seller allocation with deterministic Largest Remainder; proportional cumulative refund reversal; negative Seller Payable recovery from future NET before payout.
- Duplicate/replayed/concurrent actions do not duplicate ledger entries or over-reserve balances.

Use SQL verification assets under `supabase/tests/` and read-only diagnostics under `supabase/ops/`. Never run write diagnostics against Live.

## 5. Private Storage
In staging, use synthetic files to verify private buckets, authorized upload/download, cross-seller denial, server-side content-signature validation, MIME/size limits, missing-object rejection, signed URL expiry/revocation, and entitlement revocation. MIME metadata and RLS do not validate file bytes. Keep digital transfer disabled until runtime tests pass.

## 6. Payments, refunds, and payouts
No provider is selected or connected. Do not register, pay, or connect one without written owner approval after advance cost and contract review.
Before accepting funds, obtain written confirmation of Bangladesh marketplace eligibility, digital-goods acceptance, BDT methods/fees, settlement timing, sub-merchant/split settlement, refunds, disputes, and payout terms. Implement server-side checkout and raw-body webhook signature verification; validate merchant, order, amount, BDT currency, event freshness, provider reference, and idempotency. Browser redirects are never proof of payment.
Sandbox-test invalid signatures, wrong amounts/currency, duplicates, concurrency, replay/out-of-order events, failed checkout, full/partial refunds, disputes, balanced reversals, and reconciliation. Preserve approved Seller NET reversal and future-earnings debt recovery rules. Payout requests and externally verified settlement accounting do not initiate transfers. Obtain independent security/accounting review before real funds.

## 7. Deployed browser tests
After a verified non-production deployment exists, test its exact public URL in clean desktop/mobile browsers: direct-route refresh, signup/confirmation, login/logout/recovery, customer order, seller application/moderation, product upload, entitlement download, order history, seller payable/payout request, Admin review, console/network errors, session expiry, responsive layout, and correct staging project configuration. Mocked local Playwright is not a substitute.

## 8. Backup and independent review
Create a full off-site database backup using an approved method and restore it into an isolated environment. A schema dump or targeted snapshot is not a full backup. Record timestamp, source ref, artifact location, encryption/access controls, restore target, operator, and results. Independently review RLS, Storage policies, triggers, helper functions, SECURITY DEFINER authorization paths, Seller NET/refund/payout accounting, and provider reconciliation.

## 9. Production Release Gate
- [ ] Staging identity and cost approval documented.
- [ ] Active migrations and schema assertions pass on staging.
- [ ] Hosted Auth lifecycle and role isolation pass.
- [ ] Private Storage and content validation tests pass.
- [ ] Deployed desktop/mobile browser tests pass.
- [ ] Provider contract/fees approved; sandbox payment/refund/dispute/payout/reconciliation pass.
- [ ] Seller NET, refund, payout, clearing, and ledger accounting independently reviewed.
- [ ] Full off-site backup and verified restore pass.
- [ ] No unresolved critical/high independent security findings.
- [ ] Monitoring, incident response, rollback, and legal/privacy/consumer/tax requirements reviewed.
- [ ] Separate explicit approval obtained for every production migration, deployment, and activation.

Until every applicable item has evidence, status is **NOT RELEASED**. Do not advertise payment readiness or accept real customer funds.

## 10. Historical inventory and current selected project
The 2026-12-21 inventory in `supabase/ops/migration_inventory_blocker.md` describes project `botosranvfrifjfudbtc` only. Main browser configuration selects `sgtxegownblxckdxlmbs`; its migration history, schema, plan, and backup/restore posture must be independently confirmed. Do not replay migrations 001–014 on the historical project, and do not assume they are present on the selected project. Main migrations 015–019 and refund lifecycle drafts are not authorized for Live. The legacy ref `gfayftyjrbpxnajxtcve` is not a compatible staging shortcut. No production DDL or activation is authorized by this runbook.
