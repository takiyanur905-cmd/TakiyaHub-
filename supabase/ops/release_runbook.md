# TakiyaHub staging and production release runbook

Fail-closed operational checklist. A green CI run is not production approval.

## 0. Safety boundaries
- Canonical primary Supabase project observed in the connected TakiyaHub organization on 2026-12-22: `sgtxegownblxckdxlmbs` (ap-southeast-1, ACTIVE_HEALTHY). Verify the exact migration inventory against the live project before any migration; never replay an applied migration.
- Branch migrations 015–016 and the Main-schema refund lifecycle draft are not applied to Live.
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
4. Apply the exact reviewed active Marketplace migration chain from `supabase/migrations/` in filename order to the dedicated staging project. The active chain currently contains migrations 001–016; verify the exact branch inventory and CI release-gate output first.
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

### Trusted digital-file byte validation (draft implementation)
The proposed `validate-product-file` Edge Function downloads the private Storage object on the trusted server, checks the actual bytes against the recorded MIME/size, computes SHA-256, and records version-bound evidence. The database publication trigger requires matching evidence. This is content-type/signature validation, **not malware scanning** or a virus-free guarantee. ZIP-based Office/EPUB containers remain rejected until safe archive-entry inspection exists. Buyer downloads remain disabled.

Before any approved non-production deployment:
1. Confirm the exact staging project ref and the exact deployed frontend origin. Do not use the canonical primary project as a test target without separate approval.
2. Configure Edge Function secrets in the approved staging project only: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and `ALLOWED_ORIGIN`. Set `ALLOWED_ORIGIN` to the exact HTTPS frontend origin (scheme + host + optional port), with no path and no wildcard. Never paste secret values into GitHub, browser config, chat, or logs.
3. Deploy only `supabase/functions/validate-product-file/` after explicit deployment approval. Do not enable buyer download or change `DIGITAL_FILE_TRANSFER_ENABLED`.
4. With authorized synthetic seller accounts, verify valid PDF/image/audio/video/text uploads, invalid signatures, MIME mismatch, size mismatch, missing object, inactive/non-owner seller, wrong Origin, malformed request, and object replacement during validation. Verify the database evidence binds to the current Storage `updated_at` and that publication fails after any object-version change.
   The repository CI also runs isolated Node unit tests for the byte-signature detector (`node --test scripts/test-product-file-sniff.mjs`). These tests cover supported signatures, MIME spoofing, invalid UTF-8, obvious active HTML, empty content, and ZIP-container rejection; they do not replace hosted Storage/Edge Function integration tests.
5. Verify failed uploads restore prior metadata or leave the listing unpublished; inspect cleanup failures. Confirm Admin review is reachable only after successful validation.
6. Record the deployed function version, project ref, origin, test evidence, and rollback procedure without recording secrets or user file contents.

Until hosted tests pass on an approved staging project, this Edge Function and its SQL remain draft-only; do not apply the draft SQL to Live. A green disposable PostgreSQL CI run does not prove hosted Storage/Edge Function behavior.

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

### Fresh connected-project observation (read-only, 2026-12-22)
- The canonical TakiyaHub project is currently `ACTIVE_HEALTHY` in `ap-southeast-1`.
- No Supabase development branches and no deployed Edge Functions were listed at inspection time. Therefore the proposed `validate-product-file` function is not hosted yet, and there is no dedicated hosted staging branch.
- The 14 listed public application tables had RLS enabled. This is a point-in-time table inventory, not proof that every policy or hosted user journey is correct.
- Supabase security lint reported 14 public `SECURITY DEFINER` functions executable by `authenticated`. Read-only catalog inspection returned 19 public `SECURITY DEFINER` functions total; all inspected functions use an empty search_path, and 5 trigger/backend functions were not executable by `anon` or `authenticated`. The callable functions include ownership/role checks in the inspected definitions, but the warning remains a required independent authorization review; do not suppress it or revoke RPC access indiscriminately.
- The live `takiyah_private_read` Storage policy still calls `can_read_digital_product_file(text)` with only the product folder. That helper checks paid product entitlement but does not bind the read to a registered `product_files.object_path`, and the inspected definition does not include completed item-refund exclusion. PR #40 contains a review-only exact-object/refund-aware replacement plus disposable CI tests. Do not apply it to Live without separate approval; keep digital transfer disabled.
- The current Live schema does not yet contain the proposed `product_file_content_validations` evidence table or deployed byte-validation function. The existing Live listing-review function checks for a Storage object but does not itself inspect actual file bytes. Keep digital publication/transfer blocked until the reviewed draft gate is separately approved and applied in a suitable staging environment.

## 10. Canonical primary state (read-only inventory 2026-12-21)
The canonical primary project observed on 2026-12-22 is `sgtxegownblxckdxlmbs` in ap-southeast-1. The connected-project migration inventory must be rechecked before any schema operation; do not rely on older migration counts or replay any applied migration. The legacy project `gfayftyjrbpxnajxtcve` is incompatible as staging. A full off-site backup/restore is not established. No production DDL or activation is authorized by this runbook.
