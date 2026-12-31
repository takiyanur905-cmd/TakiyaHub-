# TakiyaHub Release Gate Evidence Checklist — 2026-12-31

Status: documentation-only operational checklist for PR #157. This file is not production authorization.

## Decision rule

Do not enable seller uploads, buyer digital transfer, checkout, refunds, or payouts until every applicable gate below has current, retained evidence and the required independent review and owner approval. A green GitHub Actions run is necessary but not sufficient.

## Gate register

| Gate | Required evidence to close | Current evidence/status | Release decision |
|---|---|---|---|
| Live migration ledger count | Full ordered ledger, unique version/name pairs, no null keys | Read-only list and bounded SQL pages both show 41 rows; 41 unique pairs; no null keys. One earlier API response returned 40 and was treated as incomplete after repeat verification. | Count discrepancy closed; mapping/replay gate remains open |
| Five Live-to-repository migration mappings | Verified restored-clone SQL/content comparison and independent signoff for non-identical pairs | Source/catalog review recorded three exact matches, one whitespace/comment-normalized match, and one source-level guard-form difference. | OPEN |
| Full private backup | Approved full backup, encryption/access controls, artifact integrity/checksum, operator/time/source recorded | No backup created or downloaded. | BLOCKED |
| Restore baseline | Restore into isolated Supabase/Postgres 17 environment; include required Auth/Storage metadata/policies/triggers and verify catalog/ledger | No restored Live clone. Current execution environment lacks Docker/Podman, Supabase CLI, and psql. | BLOCKED |
| Candidate migration replay | Apply the three candidate-only migrations in dependency order to a disposable copy of the restored baseline; retain output and before/after catalog diffs | No restored-clone replay or dry-run. | BLOCKED |
| PostgreSQL CI | Exact current HEAD workflow results, with PG16 and PG17 legs where applicable | Earlier CI runs passed on earlier exact commits. No workflow run was returned for documentation commit 4f298c430fb224c356a57cc8ba653d9827c0a7cc at the last check. | RECHECK exact HEAD |
| Storage hosted acceptance | Real non-production Storage API tests: seller draft upload, submitted/published denial, cross-seller/buyer/anonymous denial, byte validation, signed URL expiry/revocation | Disposable CI/local Supabase tests exist; hosted acceptance against a separately approved non-production project is not evidenced. | BLOCKED |
| Auth/email/browser acceptance | Synthetic customer/seller/admin lifecycle, confirmation/recovery, session expiry, direct refresh, desktop/mobile clean-browser journeys, console/network evidence | No complete hosted external-browser acceptance package. | BLOCKED |
| Scanner image supply chain | Compatible Node runtime, immutable base-image digest, current vulnerability scan/SBOM or equivalent, reviewed scanner and ClamAV image digests | Worker Dockerfile now pins node:22-alpine to immutable digest `sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400`; digest pinning improves reproducibility but does not prove the image is vulnerability-free. Current exact-image vulnerability scan/SBOM evidence and independent supply-chain review remain absent. | BLOCKED |
| Scanner private operations | Private host, secrets, restricted egress, persistent signature DB, single-worker/lease safety, monitoring, alerting, resource limits, restore/restart test | Worker source/Compose/tests exist; no private host provisioned or operational acceptance. | BLOCKED |
| Malware runtime acceptance | Real benign and EICAR files through private Storage -> worker -> DB attestation -> download deny/allow path; scanner outage and stale-signature fail-closed tests | Disposable CI integration exists on earlier exact HEAD; no deployed private host or hosted end-to-end evidence. | BLOCKED |
| Security review | Independent reviewer checks RLS, Storage policy OR semantics, SECURITY DEFINER call chains, service-role boundaries, download grants, scanner and auth | Internal source review exists; PR review list and threads were empty at last check. | BLOCKED |
| Accounting review | Independent review of balanced journals, duplicate/concurrent callbacks, refunds, Seller NET, debt offsets, payout settlement | Synthetic CI fixtures exist; independent external accounting/security signoff absent. | BLOCKED |
| Payments | Written Bangladesh marketplace/digital-goods eligibility, provider contract/fees/settlement terms, sandbox callbacks and refund/dispute tests | No provider selected/connected; PortPos application was rejected. | BLOCKED |
| Production authorization | Fresh evidence for all applicable gates, explicit owner go/no-go, reviewed forward-only plan | User has previously authorized a batch of necessary work, but technical gates above remain open. | NOT AUTHORIZED |

## Candidate-only migration order

1. `20261225170000_atomic_portpos_ipn_finalization.sql`
2. `20261228150000_lock_submitted_digital_storage.sql`
3. `20261228170000_fail_closed_product_file_malware_scan_gate.sql`

This order is for isolated restored-clone testing only. It does not authorize application to Live.

## Non-negotiable stop conditions

- Backup or restore cannot be proven complete and recoverable.
- The restored ledger is not exactly reconciled, or any version/name/content mapping is unresolved.
- CLI proposes unexpected DDL or migration-history edits.
- A migration, runtime test, policy assertion, or catalog diff fails or is unexplained.
- Scanner cannot prove exact-object/hash/size/MIME binding, fresh signatures, and fail-closed behavior.
- Any required independent reviewer cannot sign off.
- Any step requires paid infrastructure or a new external provider without advance cost disclosure and explicit approval.

## Actions explicitly not performed by this checklist

No Live DDL, migration repair/replay, Storage policy change, Edge Function deployment, Auth setting change, feature-flag change, payment activation, refund, payout, production merge, or production deployment was performed. No production backup or restore was performed.

## Owner-facing next executable route

1. Arrange an approved private environment with Docker/Podman, Supabase CLI, psql, compatible PostgreSQL 17/Supabase services, encrypted disk, and secure deletion controls; no paid hosted branch is required or proposed.
2. Take and verify a full private backup using the supported Supabase process, separately preserving/reconciling platform-managed Auth/Storage policies, triggers, objects, and metadata.
3. Restore to an isolated baseline; verify all 41 migration pairs and relevant catalog objects.
4. Replay the three candidate migrations on a second disposable copy; retain logs/checksums and exact before/after diffs.
5. Obtain independent database/security/accounting review.
6. Complete hosted acceptance and payment eligibility/sandbox work before any real marketplace transaction.
7. Only then prepare a separate, explicit production go/no-go decision.


## Hosted staging migration rehearsal — 2026-12-31

A no-production-write rehearsal was completed against the existing free TakiyaHub-Staging project `ckxkdkqwxtkplfiwhmay` (PostgreSQL 17.12, ap-southeast-1). The three candidate-only migrations were applied in dependency order using the exact SQL from candidate HEAD `30694af85abc11263b8c1373cec9e14b386f75fa`:

1. `20261225170000_atomic_portpos_ipn_finalization`
2. `20261228150000_lock_submitted_digital_storage`
3. `20261228170000_fail_closed_product_file_malware_scan_gate`

All three migration operations returned success. The staging migration ledger now contains 44 entries. Read-only post-apply checks returned true for: atomic PortPos finalizer existence; malware scan table; trusted malware recorder RPC; Storage mutation invalidation trigger; seller upload policy restricted to draft/rejected; seller delete policy restricted to draft/rejected. Both Storage buckets remain private. No production project was changed.

Scope limits:
- This is a staging schema/migration rehearsal, not a restored Live clone or proof of the five historical migration content mappings.
- The staging project has no deployed Edge Functions; no hosted Auth/Storage API acceptance, real file upload/scan/download, email/browser journey, or payment callback was performed.
- The staging database remains test-only and is not production-authorized.
- The staging project now reports 18 SECURITY DEFINER linter warnings: the prior 17 plus the new authenticated customer submission RPC (which is intentionally SECURITY DEFINER and has an auth.uid()/order-owner check). The critical-severity issue query returned no findings. Independent review of all 18 remains required.
- No backup/restore, malware scanner hosting, payment activation, Production migration, Edge Function deployment, or Production release was performed.


## Manual bKash/Nagad payment candidate — 2027-01-01

A separate candidate branch `feat/manual-payment-bkash-nagad-first-sale` adds a manual payment workflow without relying on PortPos:

- Customer submits an exact BDT order amount, payment method (bKash Personal or Nagad Personal), sender phone, and transaction reference through an authenticated database RPC.
- The customer-supplied reference is unverified and never changes the order to Paid.
- A JWT-verified Edge Function authenticates the reviewer and requires an active Admin profile before invoking the service-only review RPC.
- Admin approval rechecks the pending order and posts the existing zero-commission Seller NET accounting journal in the same database transaction; rejection leaves the order unpaid.
- Duplicate method/reference and duplicate active order submissions are constrained in the database.
- No personal receiving number is published in browser config. `manualPaymentEnabled` and `manualPaymentBusinessAccountsVerified` both remain `false`, and receiver-number fields are blank. Checkout/payment is fail-closed.
- The new migration was applied to the existing free Staging project. Read-only checks confirmed the table, customer submission RPC, service-only review RPC, table read-only ACL, RLS, and unique reference index. All six checks returned true.
- PostgreSQL 17 integration fixture/workflow passed on commit `b651b2a1a0e487be07f31912505f97f3b0e8df70` (GitHub Actions run `53010147813`, job `manual-payment-postgres`): default-disabled rejection, customer submission, Admin approval, rejection, ACL, idempotency, Seller NET journal, Edge Function type-check and browser JavaScript syntax all succeeded.

This candidate does not solve digital-file upload/download release gates, backup/restore, scanner hosting, independent review, or Production payment activation. No live payment was collected and no Production project was changed.


## Payment-account eligibility check — 2026-12-31

Official provider terms were checked before any payment activation:

- bKash Customer/Personal Account Terms say the App/account is for personal, non-commercial use and prohibit business-related financial transactions. bKash's official PRA page says PRA is a business account for eligible micro/small businesses; an existing personal bKash number cannot be transferred to PRA, and a previously-used bKash number cannot be used for a new PRA. The owner previously confirmed the configured bKash number is a regular Personal account, not PRA/Merchant. Therefore that number must not be used to collect marketplace business payments.
- Official Nagad Terms prohibit commercial exploitation of services without an agreement; Nagad's official Merchant Pay service describes payment to a merchant account. No evidence of an approved Nagad Merchant receiving account or written commercial acceptance has been obtained.
- The candidate no longer publishes either personal number as a payment receiver. `manualPaymentEnabled`, `manualPaymentBusinessAccountsVerified`, and the database-owned `manual_payment_settings.enabled` remain `false`; receiver numbers are blank/null. The customer RPC rejects submissions unless the server-side flag, eligible business accounts and provider-terms review are all recorded. No manual payment can be collected.
- Before any activation, obtain a provider-eligible bKash PRA/Merchant or merchant arrangement and a Nagad Merchant arrangement (if both methods are offered), verify the exact receiver account and fees/limits, and retain provider confirmation. If the existing bKash personal number is to be used for public support contact, keep it separate from payment instructions.

Official sources:
- bKash Personal Account Terms: https://www.bkash.com/en/page/terms-of-use-bkash-app
- bKash Personal Retail Account: https://www.bkash.com/en/page/personal-retail-account
- bKash online business payments: https://www.bkash.com/en/business/online-business
- Nagad Terms: https://www.nagad.com.bd/terms-of-use/
- Nagad Merchant Pay: https://nagad.com.bd/services/?service=merchant-pay
