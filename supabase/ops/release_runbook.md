# TakiyaHub staging and production release runbook


> **Current candidate status (2026-12-29):** This runbook is append-only and contains historical checkpoints; older exact-HEAD CI sections below are not current evidence. For the current candidate HEAD `5215d562583f5689ff2d689bdf43d670d345da6e`, use the live status and release blockers in [PR #157](https://github.com/takiyanur905-cmd/TakiyaHub-/pull/157). The PR remains Draft and unmerged; CI success does not authorize production changes.

Fail-closed operational checklist. A green CI run and a deployed static website do not by themselves authorize real transactions.

> **Live read-only checkpoint (2026-12-28):** Canonical project `sgtxegownblxckdxlmbs` is ACTIVE_HEALTHY on Postgres 17. Supabase records 41 applied migration versions. The repository-to-live migration filename/version map is not fully reconciled; do not run `supabase db push`, repair history, rename files, or apply production DDL until that separate gate is reviewed. The public site deployment from `main` succeeded at commit `5dcffe02f6ec4f32805fdef742b1516dc3f1280d`. The historical 2026-12-23 checkpoint remains in `docs/LIVE_RELEASE_CHECKPOINT_2026-12-23.md` and must not be treated as current migration-count evidence.

## 0. Safety boundaries

- Canonical project: `sgtxegownblxckdxlmbs`, region `ap-southeast-1`.
- Live Supabase migration history contains 41 records as of 2026-12-28. Five live version/name pairs differ from current repository filenames, and `20261225170000_atomic_portpos_ipn_finalization.sql` is present in the repository without a matching applied version in the live history. The candidate adds three further migrations not yet recorded as applied. This is a migration identity/content reconciliation blocker: do not rename, repair, replay, or push migrations until each live version is mapped to its exact SQL content and a forward-only plan is independently reviewed.
- Historical project `botosranvfrifjfudbtc` and legacy project `gfayftyjrbpxnajxtcve` are not deployment targets for TakiyaHub.
- Never reset, drop, rename, or recreate the canonical primary database.
- No service-role key, database password, SMTP password, payment secret, or webhook secret may enter browser code, GitHub, chat, or public logs.
- Payment provider connection, real-fund acceptance, refund completion, payout transfer, and digital-file transfer remain disabled until their specific release gates pass.
- Stop on the first SQL/test error. Never skip migrations or manually edit Supabase migration history.

## 1. Completed release evidence

- PR #68 merged to `main`: https://github.com/takiyanur905-cmd/TakiyaHub-/pull/68
- Merge commit: `cafb96e64e3b7a62792f0df535fa94c15807a8f7`.
- Exact-main CI run #2363 passed 7/7 jobs: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51162439328
- GitHub Pages deploy run #7 succeeded: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51162439432
- Public URL: https://takiyanur905-cmd.github.io/TakiyaHub-/
- Live Supabase migration history: 41 migration records captured read-only on 2026-12-28. Exact repository filename/version/content mapping remains an open release gate.
- Live data preflight at release time: 0 Auth users, 0 orders, 0 products, 0 uploaded Storage objects; 6 pre-created ledger accounts.
- The full CI includes disposable PostgreSQL schema/release gates, RLS/RPC adversarial tests, payout/Seller NET tests, and desktop/mobile browser smoke. These are not substitutes for hosted Auth/email/JWT, real Storage API, full deployed-browser acceptance, provider transactions, backup restore, or independent external review.

## 2. Remaining staging/hosted acceptance

1. If a separate staging project is created, obtain explicit approval and advance cost disclosure first.
2. Verify project ref, region, plan, ownership, and non-production purpose.
3. Take a recoverable staging backup and verify restore before applying migrations.
4. Apply only the reviewed Marketplace migrations in filename order; exclude `supabase/legacy_migrations/`.
5. Verify migration history, schema, constraints, indexes, functions, grants, RLS policies, and private Storage buckets.
6. Use synthetic customer, seller, and admin accounts to test real hosted Auth, email confirmation, login/logout, recovery, role isolation, catalog, order, seller application, moderation, and Admin flows.
7. Test the exact public URL in clean desktop/mobile browsers, including direct page refresh, session expiry, responsive layout, console/network errors, and the expected Supabase project configuration.

## 3. Auth and first administrator

1. Do not create Auth users or send emails without the authorized synthetic-account workflow.
2. Confirm exact Auth UUID/email from the Auth record.
3. Review `supabase/ops/bootstrap_first_admin.template.sql`; substitute placeholders only in a trusted SQL session and execute once using the approved database-owner role.
4. Verify the intended Admin account is active and no unintended Admin exists.
5. Record evidence without passwords, tokens, secrets, or personal data.

## 4. Accounting and operational acceptance

Use separate authorized synthetic customer, seller, and admin accounts. Test:

- Customer profile lifecycle, catalog, database-priced order creation, unpaid cancellation, and entitlement authorization.
- Seller application/approval, product metadata, own order-item visibility, payable summary, payout bounds, one-open-request rule, and pending cancellation.
- Admin moderation, order status/audit, payout approval/rejection, and settlement recording only after independent external-transfer verification.
- Cross-account denial for customer/admin data and seller-to-seller orders/files/payout requests.
- Balanced journals; 0% initial commission; Seller NET as seller payable; proportional multi-seller allocation with deterministic Largest Remainder; proportional cumulative refund reversal; negative Seller Payable recovery from future NET before payout.
- Duplicate/replayed/concurrent actions do not duplicate ledger entries or over-reserve balances.

## 5. Private Storage

In a non-production environment, use synthetic files to verify private buckets, authorized upload/download, cross-seller denial, server-side content-signature validation, MIME/size limits, missing-object rejection, signed URL expiry/revocation, and entitlement revocation. MIME metadata and RLS do not validate file bytes. Keep digital transfer disabled until runtime tests pass.

## 6. Payments, refunds, and payouts

No provider is selected or connected. Do not register, pay, or connect one without written owner approval after advance cost and contract review.

Before accepting funds, obtain written confirmation of Bangladesh marketplace eligibility, digital-goods acceptance, BDT methods/fees, settlement timing, sub-merchant/split settlement, refunds, disputes, and payout terms. Implement server-side checkout and raw-body webhook signature verification; validate merchant, order, amount, BDT currency, event freshness, provider reference, and idempotency. Browser redirects are never proof of payment.

Sandbox-test invalid signatures, wrong amounts/currency, duplicates, concurrency, replay/out-of-order events, failed checkout, full/partial refunds, disputes, balanced reversals, and reconciliation. Preserve approved Seller NET reversal and future-earnings debt recovery rules. Payout requests and externally verified settlement accounting do not initiate transfers. Obtain independent security/accounting review before real funds.

## 7. Backup and independent review

**Live security snapshot (read-only, 2026-12-28):** Supabase Security Advisor returned 17 authenticated-callable `SECURITY DEFINER` functions and one Auth warning: leaked-password protection is disabled. A direct catalog query confirmed all 17 authenticated-callable functions use an empty `search_path`, are not executable by `anon`, and are not executable by `service_role`. The 17 include three functions not covered by the older 14-function source review: `admin_review_account_lifecycle_request`, `admin_review_order_refund`, and `seller_record_service_event`. No critical-severity Advisor findings were returned in this snapshot. This does not close independent review; inspect the three additional call chains and enable leaked-password protection only after owner review in the Supabase Auth settings. No live setting was changed.

**Focused source/call-chain review (2026-12-28; internal review, not independent signoff):**

- `admin_review_account_lifecycle_request(uuid,text,text)`: source in `20261223045817_admin_workflow_rpc_only_guards.sql`; checks `public.is_admin()`, constrains decisions/reason length, locks the pending request with `FOR UPDATE`, prevents reactivation after permanent deletion, and writes reviewer attribution. The helper `is_admin()` is itself SECURITY DEFINER with empty search_path and evaluates only the current `auth.uid()` against an active Admin profile.
- `admin_review_order_refund(uuid,text,text)`: source in `20261223130714_item_level_refund_delivery.sql`; requires an active Admin, validates decision/reason, locks payment -> order -> order items -> refund, checks payment/order/customer and item allocation consistency, enforces the digital-file filing deadline, blocks standard approval when delivery/access evidence exists, and records a review event. It does not perform provider refund or money movement.
- `seller_record_service_event(uuid,text,text,text)`: source in `20261223130714_item_level_refund_delivery.sql`; requires an authenticated actor, locks the order and item, restricts event creation to the assigned active seller or Admin, blocks while a refund is reserved/under review, and relies on unique partial indexes to prevent duplicate started/completed events.
- Live catalog ACL snapshot for these three functions: `anon EXECUTE=false`, `authenticated EXECUTE=true`, `service_role EXECUTE=false`; all three have empty `search_path`. No obvious direct authorization bypass was identified in this focused pass. Remaining limitations: this was an internal source/catalog review, not an adversarial independent audit; test cross-role behavior and concurrency on disposable data and obtain independent signoff before release.

- Live `20261225141201_product_file_content_validation` -> candidate `20261225160000_product_file_content_validation.sql`: source-level comparison found the same publication condition and guarded exception, expressed as a combined `IF` in Live versus nested `IF` blocks in the candidate; comments/formatting also differ. This is not byte-identical, and independent database-level confirmation on a verified restored clone remains required.
- Live `20261225141206_portpos_payment_attempts` -> candidate `20261225160001_portpos_payment_attempts.sql`: equivalent after comment/whitespace normalization.
- Live `20261228075553_tighten_product_file_mime_allowlist` -> candidate `20261225170718_tighten_product_file_mime_allowlist.sql`: exact stored-statement string match.
- Live `20261228075554_restore_private_product_file_read_policy` -> candidate `20261227120000_restore_private_product_file_read_policy.sql`: exact stored-statement string match.
- Live `20261228075556_item_scoped_digital_access_grant` -> candidate `20261228140000_item_scoped_digital_access_grant.sql`: exact stored-statement string match.

The five Live-to-candidate migration mappings have been identified and compared against Live's stored statements. Three are byte-identical, one is token-equivalent after comment/whitespace normalization, and the product-file validation pair has the source-level guard-form difference described above; independent database-level confirmation remains open. Repository filenames were not renamed. Three candidate SQL files have no corresponding Live migration-history version: `20261225170000_atomic_portpos_ipn_finalization.sql`, `20261228150000_lock_submitted_digital_storage.sql`, and `20261228170000_fail_closed_product_file_malware_scan_gate.sql`. Their source/dependency review is documented below; the forward-only rollout plan remains open for independent review. The candidate-only `20261228190000_fail_closed_content_validation_role_claim.sql` was removed because `coalesce(auth.jwt()->>'role','') <> 'service_role'` already rejects a NULL/missing role claim and is behaviorally equivalent to the proposed `IS DISTINCT FROM` form. No migration history was changed and no migration was replayed or pushed.



**Candidate-only migration source review (2026-12-28; internal review, not independent signoff):**

- `20261225170000_atomic_portpos_ipn_finalization.sql`: reviewed against the already-Live `portpos_payment_attempts` schema and `record_verified_order_payment` accounting RPC. It locks the exact attempt, validates the provider reference/invoice/BDT amount, invokes the existing payment-and-ledger RPC, and marks the attempt verified in the same transaction. A committed duplicate callback returns only the matching verified payment record; mismatches and incompatible states fail. The RPC is restricted to `service_role`. This does not connect or enable PortPos; provider credentials, webhook verification, sandbox acceptance, and independent accounting/security review remain separate gates.
- `20261228150000_lock_submitted_digital_storage.sql`: reviewed against the Live Storage policy catalog. It replaces the two seller policies that currently permit `pending_review`; the separately named stricter seller INSERT/DELETE policies remain in place, and PostgreSQL's permissive-policy OR behavior means removing the broader policies is necessary. The migration narrows uploads/deletes to seller-owned `draft` or `rejected` digital listings. It remains unapplied on Live.
- `20261228170000_fail_closed_product_file_malware_scan_gate.sql`: reviewed for its exact-object binding, service-role-only recorder RPC, evidence constraints, RLS/ACL boundaries, and Storage UPDATE/DELETE invalidation trigger. The evidence is bound to the current Storage object id/update timestamp and trusted content-validation hash. This migration does not operate a malware scanner; the private worker, host, egress controls, monitoring, and real-file acceptance remain unprovisioned, so digital delivery remains disabled.

**Live digital-delivery safety snapshot (read-only, 2026-12-28):** the canonical project has an `ACTIVE` `download-digital-product` Edge Function (version 1, `verify_jwt=true`, deployed source SHA `0a801d91a51fc37fec00ffba054d5bb3c74efd430fafa333638c1eeb0e0097ff`). Its deployed handler differs from the candidate handler: the deployed source does not query `product_file_malware_scans` or require a clean scan attestation before calling `createSignedUrl`; it also has no `DIGITAL_FILE_TRANSFER_ENABLED` guard. The candidate handler contains the scan-evidence check, but the Live `product_file_malware_scans` table and `record_product_file_malware_scan` RPC are absent because the malware-gate migration is not applied. Therefore the deployed endpoint is not evidence of a malware-gated release and must not be treated as safe for digital delivery. Do not deploy/replace the function or apply migrations without the separate approved Release Gate.

The Live Storage catalog also shows `takiyah_private_seller_upload` and `takiyah_private_seller_delete` policies still allow `pending_review` in addition to `draft` and `rejected`. The `submitted_digital_product_storage_immutable` trigger exists, but it does not replace the narrower INSERT policy needed to prevent new objects being attached to a submitted listing. Candidate migration `20261228150000_lock_submitted_digital_storage.sql` narrows these policies to editable states and remains unapplied. Live `record_product_file_content_validation` uses the null-safe `coalesce(role,'') <> 'service_role'` check, which already rejects a missing role claim. The redundant candidate `IS DISTINCT FROM` migration was removed because it is behaviorally equivalent. No Live code, policy, function, or table was changed during this audit.

Create a full off-site database backup using an approved method and restore it into an isolated environment. A schema dump or targeted snapshot is not a full backup. Record timestamp, source ref, artifact location, encryption/access controls, restore target, operator, and results. Independently review RLS, Storage policies, triggers, helper functions, SECURITY DEFINER authorization paths, Seller NET/refund/payout accounting, and provider reconciliation.

## 7A. Forward-only migration rollout plan (prepared 2026-12-28; not production authorization)

This is a controlled sequence, not permission to deploy. No Live DDL, migration-history write, Edge Function deployment, Auth setting change, or provider activation is authorized by this document.

### A. Read-only dependency preflight

The canonical project was checked read-only on 2026-12-28:

- 41 migration-history rows exist.
- Live `20261225141206_portpos_payment_attempts` is the content-equivalent predecessor for repository migration `20261225160001_portpos_payment_attempts.sql`; the Live `portpos_payment_attempts` table and `record_verified_order_payment(uuid,text,text,bigint,bigint,text)` RPC exist.
- Live `product_files`, `product_file_content_validations`, and `record_product_file_content_validation(...)` exist.
- Live `product_file_malware_scans` and `record_product_file_malware_scan(...)` do not exist yet.
- Read-only row counts were 0 for `portpos_payment_attempts`, `payment_records`, `orders`, `products`, `product_files`, and `product_file_content_validations`. Recheck immediately before any future approved rollout; these counts are a dated snapshot, not a guarantee.
- The three candidate migration versions are absent from Live history:
  `20261225170000_atomic_portpos_ipn_finalization.sql`,
  `20261228150000_lock_submitted_digital_storage.sql`, and
  `20261228170000_fail_closed_product_file_malware_scan_gate.sql`.

### B. Required migration order and dependencies

On a clean, isolated staging project only, after a verified restorable backup and independent SQL review, apply the reviewed Marketplace migrations in chronological filename order. For the three currently unapplied candidate migrations, the dependency order is:

1. **`20261225170000_atomic_portpos_ipn_finalization.sql`** — depends on the already-present PortPos attempt table and verified-payment accounting RPC. It adds the service-role-only atomic finalization wrapper. It does not enable checkout or connect a provider.
2. **`20261228150000_lock_submitted_digital_storage.sql`** — narrows seller INSERT/DELETE policies to owned digital listings in `draft` or `rejected`; verify both policy definitions after application because permissive Storage policies are OR-combined.
3. **`20261228170000_fail_closed_product_file_malware_scan_gate.sql`** — depends on the existing product-file and trusted byte-validation records. It creates scan-evidence storage, a service-role-only evidence RPC, and invalidation trigger. It does not run a scanner or make downloads safe by itself.

After each migration, stop on any error and verify the expected object definitions, function ACLs, RLS state, Storage policy predicates, trigger presence, and migration record before proceeding. Run the matching CI/database/Storage API tests against disposable staging data. Do not treat SQL success alone as acceptance.

### C. Production migration-history blocker — do not bypass

Five Live version/name pairs have been mapped to equivalent repository SQL, but the repository filenames and Live version identifiers still differ. Therefore:

- Do **not** run `supabase db push`, `supabase migration repair`, manual INSERT/UPDATE/DELETE against `supabase_migrations.schema_migrations`, ad-hoc SQL replay, file renaming, or version skipping as a workaround.
- Before production DDL, an independent Supabase migration reviewer must document and validate the exact supported migration-history reconciliation method on a restored clone of the canonical database. The clone must demonstrate that already-applied equivalent SQL will not be replayed and that only the three intended unapplied migrations are applied once, in order.
- If that cannot be proven with a supported, repeatable tool workflow, stop and keep production unchanged. Do not improvise a history repair.

### D. Production go/no-go sequence (each step requires separate owner approval)

1. Obtain a full off-site backup and successfully restore it into an isolated environment. Record backup/restore evidence and access controls.
2. Re-run the read-only migration inventory, schema/object dependency checks, Storage policy inspection, and row-count preflight against the canonical project.
3. Obtain independent review of the migration-history reconciliation procedure and all three SQL files.
4. Obtain explicit owner approval for the exact migration plan, project ref, operator, time window, and rollback/forward-fix procedure. A database rollback is not assumed; prefer tested forward fixes and restore readiness.
5. Execute only the validated supported migration workflow, one migration at a time, with post-step catalog checks and stop-on-first-error behavior.
6. Deploy the candidate `download-digital-product` handler only after the malware scanner host, authenticated worker, restricted network egress, secret handling, monitoring, real-file ClamAV acceptance, and exact-object evidence tests are operational. Keep `DIGITAL_FILE_TRANSFER_ENABLED=false` until the separate digital-delivery gate is approved.
7. Keep payment checkout, refunds, and payout transfers disabled until provider contracts, sandbox reconciliation, and independent security/accounting review are complete.

This plan remains **pending independent review and explicit production authorization**. It does not change the current release status: WEBSITE DEPLOYED — TRANSACTION RELEASE BLOCKED.

## 8. Production Release Gate

- [x] Canonical project identity and current Live migration inventory captured read-only.
- [x] Five mismatched Live version/name records mapped to candidate SQL using the Live stored `statements` array; SQL equivalence evidence documented.
- [ ] Forward-only rollout plan for the three unapplied candidate migrations independently reviewed.
- [x] 41 Live migration-history records inventoried read-only.
- [x] Five Live version/name-to-repository filename mismatches documented; no migration filenames or Live history entries changed.
- [x] Exact-commit CI release gates passed.
- [x] Static website deployment succeeded.
- [x] Live least-privilege grant/RLS checks passed.
- [ ] Hosted Auth lifecycle and role isolation tested with controlled accounts.
- [ ] Private Storage API and byte-signature validation tested end-to-end.
- [ ] Live `download-digital-product` Edge Function replaced/verified against scan-enforcing source; clean malware evidence is enforced before any signed URL.
- [ ] Submitted-listing Storage INSERT/DELETE policies narrowed to editable states and verified in the approved migration rollout.
- [ ] Deployed desktop/mobile end-to-end acceptance completed in clean browsers.
- [ ] Provider contract/fees approved; sandbox payment/refund/dispute/payout/reconciliation passed.
- [ ] Seller NET, refund, payout, clearing, and ledger accounting independently reviewed.
- [ ] Full off-site backup and verified restore completed.
- [ ] No unresolved critical/high independent security findings.
- [ ] Monitoring, incident response, rollback, and legal/privacy/consumer/tax requirements reviewed.

Until every applicable item has evidence, status is **WEBSITE DEPLOYED — TRANSACTION RELEASE BLOCKED**. Do not advertise payment readiness or accept real customer funds.

## 9. Historical inventory

The 2026-12-21 inventory in `supabase/ops/migration_inventory_blocker.md` describes project `botosranvfrifjfudbtc` only. It is not evidence about the current canonical project. The legacy ref `gfayftyjrbpxnajxtcve` is not a compatible staging shortcut. Never replay migrations 001–016 on either historical project.


## 10. Marketplace candidate CI evidence — 2026-12-28 (candidate only)

The open Draft PR #157 head `20a7981607a891d31f5ca53a0df500176e7b06a0` has the following exact-head CI evidence:

- Quality Checks run `52350558770`: all 11 jobs passed, including full-schema PostgreSQL, disposable Supabase Auth lifecycle HTTP API integration, disposable Supabase Storage HTTP API integration for submitted-listing upload/delete restrictions, Seller NET payable, payout maker-checker, refund, digital-delivery draft gates, migration gate, static checks, and desktop/mobile browser smoke.
- PortPos Payment Backend run `52350558998`: passed.
- Combined delivery/refund draft runtime run `52350558685`: passed.
- Malware Scanner Worker run `52350558881`: passed, including worker/ClamAV draft checks.

These are candidate-branch CI results against disposable/test infrastructure. They do **not** complete the hosted acceptance items in Section 8: hosted Auth/email, hosted Storage and byte-signature validation, production migration reconciliation, deployed-domain desktop/mobile acceptance, backup/restore, scanner hosting/egress/monitoring, or independent security/accounting review. The PR remains open and Draft. No production migration, Auth setting, Storage policy, Edge Function, payment, refund settlement, payout transfer, or digital-file transfer was activated. Keep the overall status **WEBSITE DEPLOYED — TRANSACTION RELEASE BLOCKED**.


## 11. Exact latest-head candidate CI recheck — 2026-12-29 (candidate only)

The open Draft PR #157 was rechecked at exact HEAD `d3a069e4e41b90e7393e07306adc0b0c55ae7199`. All four workflows completed successfully:

- TakiyaHub quality checks run `52354195725`: all 11 jobs passed.
- PortPos Payment Backend Checks run `52354195659`: passed.
- Combined delivery and refund draft runtime gate run `52354195656`: passed.
- Malware Scanner Worker Draft Checks run `52354195646`: passed.

These exact-head results are disposable CI evidence only. They do not close hosted Auth/email, hosted Storage, deployed-domain browser acceptance, scanner hosting/egress/monitoring, backup/restore, migration-history reconciliation, or independent security/accounting review. PR #157 remains Draft and unmerged. No Live database, Storage policy, Edge Function, Auth setting, payment, refund settlement, payout transfer, or digital-file transfer was changed or activated.


## Migration inventory and content recheck — 2026-12-29 (read-only)

- Re-read the canonical Live `supabase_migrations.schema_migrations` inventory: 41 applied rows. The candidate branch contains 44 migration SQL files.
- Five Live version/name pairs use a different version from the current candidate filename:
  - Live `20261225141201_product_file_content_validation` / candidate `20261225160000_product_file_content_validation.sql`
  - Live `20261225141206_portpos_payment_attempts` / candidate `20261225160001_portpos_payment_attempts.sql`
  - Live `20261228075553_tighten_product_file_mime_allowlist` / candidate `20261225170718_tighten_product_file_mime_allowlist.sql`
  - Live `20261228075554_restore_private_product_file_read_policy` / candidate `20261227120000_restore_private_product_file_read_policy.sql`
  - Live `20261228075556_item_scoped_digital_access_grant` / candidate `20261228140000_item_scoped_digital_access_grant.sql`
- Direct comparison of the stored Live SQL statement arrays with candidate SQL files found exact byte-for-byte matches for the last three pairs above.
- The first two pairs are not byte-for-byte matches, but a fresh SQL-token comparison narrows the differences: the PortPos attempts migration has an identical token stream after comments/whitespace are removed (formatting only); the product-file validation migration differs only in one equivalent PL/pgSQL guard form (`IF ... AND NOT EXISTS ...` versus nested `IF ... THEN IF NOT EXISTS ... END IF; END IF`) plus comments/formatting. The condition and guarded exception are the same. This is a source-level equivalence assessment, not a migration-history repair or permission to replay either migration.
- The three candidate-only migrations absent from Live remain `20261225170000_atomic_portpos_ipn_finalization.sql`, `20261228150000_lock_submitted_digital_storage.sql`, and `20261228170000_fail_closed_product_file_malware_scan_gate.sql`.
- PR #157 was re-read after the documentation refresh: it is open, Draft, unmerged, and GitHub currently reports `mergeable=true` (no merge conflict at that check). This is not approval to merge.
- No Live SQL, migration history, Storage policy, Edge Function, Auth setting, payment, refund, payout, or digital-file transfer was changed. No migration push or history repair was attempted.


## Migration SQL token-level equivalence follow-up — 2026-12-29 (read-only)

- Compared the two remaining non-byte-identical Live/candidate migration pairs at SQL-token level after removing SQL comments and whitespace.
- `portpos_payment_attempts`: the Live stored statement and candidate file have identical SQL token sequences; differences are comments/formatting only.
- `product_file_content_validation`: the only token-level structural difference is the publication guard expressed as a combined `IF status AND delivery_type AND NOT EXISTS` in the Live statement versus an outer `IF status AND delivery_type THEN` with an inner `IF NOT EXISTS THEN` in the candidate. The guarded query and exception are otherwise identical; the forms have the same control-flow outcome for the publication condition. Comments/formatting also differ.
- Together with the three byte-identical pairs, all five Live version/name mismatches now have a source-level mapping to candidate files. This does not change the three unapplied candidate migrations, does not resolve the independent restored-clone review gate, and does not authorize `db push`, history repair, or production DDL.

## Three unapplied migration dependency and rollback review — 2026-12-29 (read-only)

A fresh catalog comparison was performed against canonical Live project `sgtxegownblxckdxlmbs`. No DDL, migration-history writes, Storage changes, or function deployment were performed.

### 1. Atomic PortPos IPN finalization

- Live prerequisites are present: `portpos_payment_attempts`, `payment_records`, and `record_verified_order_payment(uuid,text,text,bigint,bigint,text)`. The candidate finalizer and its target grant do not yet exist.
- The live attempt table has a primary key on `id`, unique indexes on `invoice_id` and `provider_reference`, an order/created index, and a partial unique index allowing only one active attempt per order. The candidate's `FOR UPDATE` on the attempt serializes callbacks for the same attempt; the underlying accounting RPC locks the order and performs the payment/ledger posting in the same transaction.
- The candidate migration is transaction-wrapped and creates/replaces one SECURITY DEFINER RPC with empty search_path, denies PUBLIC/anon/authenticated execution, and grants execution only to service_role. It does not alter existing rows, tables, or ledger definitions.
- Rollback is not a simple operational toggle: dropping/reverting the RPC after any successful callback would remove the retry/idempotency path while leaving posted payment and ledger records. Do not use a down migration after transactions have occurred; any correction must preserve accounting history and be independently reviewed.
- Remaining gate: review the actual PortPos backend signature verification, exact invoice/reference binding, retry/replay behavior and sandbox evidence together with this RPC. This SQL migration alone does not establish provider authenticity or activate checkout.

### 2. Submitted-listing Storage policy lock

- Live confirms both legacy policies still exist and allow seller upload/delete for `draft`, `pending_review`, and `rejected`. Separate `takiyah_private_insert` and `takiyah_private_delete` policies already restrict to `draft`/`rejected`.
- PostgreSQL permissive Storage policies are OR-combined. Therefore the stricter policies do not neutralize the broader legacy policies. The candidate drops and recreates the two legacy policy names with the same draft/rejected-only boundary, eliminating the pending_review path.
- The migration is transaction-wrapped and changes policy definitions only; it does not delete Storage objects or product metadata. Its main operational risk is access-policy DDL locking/brief transaction contention, not data loss. A rollback restoring the old broad predicates would reopen the exact submitted-listing upload/delete weakness and is not an acceptable default rollback.
- After approved staging application, verify the effective full policy set—not just the two replaced policy names—and run real Storage HTTP API tests for allowed draft/rejected uploads/deletes and denied pending_review operations. Keep existing stricter policies in place.

### 3. Fail-closed malware scan evidence

- Live prerequisites confirmed: `product_files`, `product_file_content_validations`, and the trusted byte-validation record RPC exist. The malware evidence table, recorder RPC, and invalidation trigger are absent.
- Candidate creates a one-row-per-product evidence table with FK cascade to `product_files`, enables RLS, revokes direct table DML including from service_role, and exposes only a service-role-claim-checked SECURITY DEFINER recorder RPC. The recorder locks and verifies the exact current Storage object and matches object id/update timestamp, metadata size/MIME, and trusted SHA-256 validation evidence before recording a verdict.
- Candidate installs an AFTER UPDATE OR DELETE trigger on `storage.objects` to invalidate evidence for the old object. It does not run a scanner. Its security depends on the scanner worker being private, authenticated, least-privileged, and the only holder of the service-role credential; that operational system is not yet deployed.
- Migration is transaction-wrapped and adds table/function/trigger objects; it does not backfill existing files. The FK cascade intentionally removes evidence when product-file metadata is deleted. Dropping the table/function/trigger as rollback would erase attestations and remove the download safety gate; do not rollback after any evidence is written or before a coordinated fail-closed download-handler decision.
- Before any activation, independently test recorder authorization, direct DML denial, object replacement/update invalidation, stale/mismatched evidence rejection, worker authenticity, ClamAV signature freshness, scanner outage behavior, and exact deployed download-handler enforcement. Keep seller uploads and buyer downloads disabled until then.

### Rollout conclusion

The dependency order remains: (1) PortPos atomic finalizer, (2) submitted-listing Storage lock, (3) malware evidence gate. This is a source/catalog review only, not independent signoff. A full restorable backup, supported migration-history reconciliation demonstrated on a restored clone, staging execution, hosted acceptance, scanner operations, independent security/accounting review, and separate explicit owner approval are still mandatory. No production rollback or reverse SQL should be improvised; prefer a tested forward correction with restore readiness.

## Release Gate coverage matrix and remaining evidence gaps — 2026-12-29 (source review)

The relevant candidate test and workflow sources were inspected after the migration dependency review. This is a source-level coverage map; no test was run against Live and no production data was changed.

### PortPos atomic IPN
- `supabase/tests/portpos_atomic_ipn_fixture.sql` builds a disposable schema around the actual Seller NET accounting RPC contract and creates success, duplicate, mismatch, forced-ledger-failure, and concurrency fixtures.
- `supabase/tests/portpos_atomic_ipn_runtime.sql` checks authenticated-role denial, service-role success, paid order + verified attempt + one payment + one balanced ledger journal, duplicate idempotency, invoice mismatch rejection, and complete rollback on a simulated ledger failure.
- `scripts/test-portpos-atomic-ipn-concurrency.sh` launches two concurrent duplicate callbacks and checks exactly one payment/journal and one identical payment ID.
- `supabase/functions/portpos-payment/index.ts` does not trust the inbound IPN payload alone: it calls PortPos' server-side invoice IPN verification endpoint and checks invoice id, merchant reference, ACCEPTED status, BDT currency, and exact amount before invoking the service-role-only finalizer.
- Remaining gap: the provider verification flow has unit/helper and disposable database coverage, but there is no evidence of a real PortPos sandbox account callback or a hosted Edge Function acceptance test. Keep checkout disabled.

### Submitted-listing Storage policy lock
- `supabase/tests/product_storage_access_runtime.sql` covers database RLS ownership, cross-seller isolation, missing/mismatched object metadata, buyer entitlement scoping, and published-object delete denial.
- `scripts/test-product-storage-api.mjs` exercises the actual disposable Supabase Storage HTTP API: seller-owned draft upload, submitted-listing late upload denial, submitted object deletion denial, cross-seller/buyer/anonymous denial, private object read isolation, MIME rejection, replacement, and draft delete.
- The migration's exact two legacy policy names are dropped/recreated with draft/rejected-only predicates. Since permissive policies OR together, verifying the complete effective policy set remains mandatory.
- Remaining gap: these are disposable local Supabase tests. They do not prove the hosted Live Storage API has the candidate policy set; Live currently retains the broad legacy policies.

### Malware scan evidence and buyer download
- `scripts/check-digital-transfer-release-guard.js` statically asserts the download handler requires recent exact-object clean scan evidence, seller upload and buyer transfer remain opt-in/off, and PortPos checkout remains disabled.
- `supabase/functions/download-digital-product/index.test.ts` checks missing/infected/error/stale/mismatched scan evidence is rejected before access-grant creation or signed URL generation, and that a clean current scan records a grant before issuing a 60-second URL.
- `workers/malware-scanner/worker.test.mjs` checks bounded downloads, exact byte-size handling, daemon truncation/error behavior, benign and EICAR verdicts, signature freshness, and stable scanner identity across the scan.
- Dedicated disposable PostgreSQL runtime coverage has now been added at `supabase/tests/product_file_malware_scan_runtime.sql` and wired into the full-schema Quality workflow immediately after the scanner RPC ACL check. It asserts anon/authenticated RPC denial, service_role direct INSERT/UPDATE/DELETE denial, rejection of a non-service JWT role claim, exact Storage object id/update timestamp binding, SHA-256 and byte-size match to trusted byte-validation evidence, rejection when that evidence is missing, acceptance of a valid clean scan, and evidence invalidation on Storage UPDATE and DELETE. The fixture runs inside a transaction and rolls back; it is not a Live test.
- The dedicated database runtime test passed in the exact-head CI confirmation below. This is disposable PostgreSQL evidence, not a Live database test. A CI ClamAV EICAR pass is not proof that a private hosted scanner is deployed or monitored.

### What the migration gate actually proves
- `scripts/check-migration-inventory.js` checks the migration directory against a reviewed filename allowlist, rejects extra/missing/duplicate entries, and checks basic dollar-quote delimiter balance. It does not reconcile the Live migration ledger, prove semantic SQL equivalence, or apply migrations safely.
- The Quality workflow's `supabase db reset` and local Storage API integration apply the repository migration set to disposable Supabase infrastructure. That is useful clone/replay evidence, not proof that the Live project with 41 recorded migrations can safely accept the candidate's three additional migrations.
- The five Live version/name mappings documented above remain a separate reconciliation issue. Do not run `db push`, repair migration history, or manually replay SQL until a supported procedure is demonstrated against a verified restored clone.

### Release decision
The source review found meaningful coverage for payment atomicity and duplicate races, Storage authorization, download fail-closed behavior, and scanner worker classification. It also identified the missing dedicated malware-migration database runtime test and the absence of hosted provider/Storage/Auth/scanner acceptance. Candidate remains Draft; no merge, deploy, payment activation, upload activation, refund completion, payout settlement, or buyer file transfer.



## Exact latest-head CI confirmation — 2026-12-29 (candidate only; HEAD `6c1d373a00f0b0bc1de5199c2c6a842e5373a159`)

All four workflows for the exact candidate HEAD completed successfully:
- TakiyaHub quality checks run `52357377985`: all 11 jobs passed, including full-schema PostgreSQL Release Gate (with the dedicated malware scan evidence exact-object/ACL/invalidation runtime test), disposable Supabase Storage HTTP API integration, disposable Supabase Auth confirmation/recovery/session lifecycle integration, desktop/mobile browser smoke, seller NET, payout maker-checker, refund/delivery gates, migration gate, and static checks.
- PortPos Payment Backend Checks run `52357377964`: passed.
- Combined delivery and refund draft runtime gate run `52357377942`: passed.
- Malware Scanner Worker Draft Checks run `52357377994`: passed.

These are exact-head CI results against disposable/test infrastructure. They do not establish hosted Auth/email or hosted Storage acceptance, deployed-domain browser acceptance, scanner hosting/egress/monitoring, backup/restore, supported Live migration-history reconciliation, or independent security/accounting review. PR #157 remains Draft and unmerged. No Live database, Storage policy, Edge Function, Auth setting, payment, refund completion, payout settlement, or digital-file transfer was changed or activated. Overall status remains **WEBSITE DEPLOYED — TRANSACTION RELEASE BLOCKED**.


## Private malware-scanner host readiness — 2026-12-29

- Added `workers/malware-scanner/OPERATIONS.md` to document a no-deploy private-host plan, secret handling, network boundaries, monitoring, acceptance sequence, and stop conditions.
- Source review of `workers/malware-scanner/compose.yaml`: no host ports are published; ClamAV image is digest-pinned; worker runs with non-root Dockerfile user, read-only root filesystem, dropped capabilities, no-new-privileges, and bounded tmpfs. Only the worker receives the `.env` file; ClamAV does not receive the Supabase service-role key.
- Important remaining hardening: both services currently attach to a normal `scanner-egress` network. Compose does not restrict outbound destinations. Host/cloud firewall or controlled egress proxy rules are required before deployment; do not assume the Compose network is an allowlist.
- Compose currently has no complete CPU/memory/process/disk ceilings, worker health endpoint, or worker health check. A running container is not evidence that scans are progressing. External process/daemon monitoring, queue-age alerts, bounded log retention, and alert-delivery tests remain required.
- Worker code explicitly assumes one replica and has no atomic database lease/claim mechanism. Do not horizontally scale it.
- No scanner host, secret, paid service, or monitoring account was provisioned. No live Supabase, Storage, database, Edge Function, upload, or download setting changed. Seller upload and buyer download remain disabled.


## Restored-clone migration reconciliation packet (docs-only update)
- Added `supabase/ops/migration_reconciliation.md` with the five known Live version/name mappings, the three candidate-only migrations, a read-only migration-history query, a stepwise restored-clone replay procedure, stop conditions, and explicit prohibitions against Live migration push/history repair.
- The packet preserves the existing source-level comparison results: three mappings byte-identical, PortPos attempts token-equivalent after comment/whitespace normalization, and product-file validation with a nested publication guard requiring database-level/independent equivalence confirmation.
- It explicitly distinguishes the last read-only Live snapshot (41 rows, 2026-12-28) from the candidate file inventory (44 files at prior inventory). Counts alone do not establish safe reconciliation.
- No backup was created or restored; no clone was provisioned; no migration CLI apply/dry-run was run; no Live query/write, DDL, migration history repair, or feature activation occurred. The next evidence gate remains a verified restored clone and independent review.
- Documentation commit: `2c5cdea8740aea563860554acd6ccfe265545236`. No runtime code changed; no new CI result is claimed for this documentation-only update.


## Fresh Live migration ledger recheck — 2026-12-29 (read-only)
- Re-read canonical project `sgtxegownblxckdxlmbs`: status ACTIVE_HEALTHY, Postgres 17.12.0.010, region ap-southeast-1.
- Live ledger returned exactly 41 version/name rows; candidate migration allowlist contains 44 filenames.
- Exact version/name comparison confirms five existing Live pairs that use different versions from current repository filenames, plus three genuinely new candidate-only migrations. Eight candidate version/name entries are absent from Live by exact pair comparison, but five are the known filename/version counterparts—not five additional SQL migrations.
- No migration apply, repair, rename, replay, DDL, or feature activation occurred. This was read-only metadata access only.
- The restored-clone and independent-review gates remain open; this read-only recheck does not establish SQL equivalence or safe production rollout.
