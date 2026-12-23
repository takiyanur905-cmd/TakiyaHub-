# TakiyaHub Release Gate Evidence and Closeout — 2026-12-23

Branch: `feature/multipage-site-navigation`  
PR: [#72](https://github.com/takiyanur905-cmd/TakiyaHub-/pull/72)  
Evidence commit at review start: `54aac2d8bf0067863d40039fbed030e34a6cfc78`  
Canonical Supabase project: `sgtxegownblxckdxlmbs` (TakiyaHub only)

## Executive status

**Not release-ready. Keep payments, refund settlement, seller payout transfers, and digital file delivery disabled. Do not merge or deploy until the owner separately approves those actions and every required gate is evidenced.**

### Completed on the evidence commit

- GitHub Actions quality workflow: all 7 jobs passed on exact commit `54aac2d` (including desktop/mobile Playwright smoke, full disposable Postgres schema, migration checks, seller NET, payout maker-checker, static checks).
- Combined delivery/refund workflow: its PostgreSQL runtime job passed on exact commit `54aac2d`.
- Browser smoke exercised six routes at 1365×900 and 390×844, navigation, horizontal overflow, hidden admin panel before authentication, and mocked signup/login/logout/password reset/recovery.
- The browser test explicitly uses a mocked Supabase client. It is **not** a live Auth, email, Storage, or deployed-site test.
- The reviewed 14 authenticated SECURITY DEFINER RPCs are documented in `docs/SECURITY_DEFINER_RPC_REVIEW_2026-12-23.md`. A fresh read-only ACL query showed 14/14 intended browser RPCs executable by `authenticated`, 0/14 by `anon`, 0/14 by `service_role`; all inspected functions have an empty fixed search_path. Do not blanket-revoke the 14 intended authenticated RPCs.
- Live Storage inspection: both `seller-application-documents` and `takiya-product-files` buckets are private. Seller evidence allows PDF/JPEG/PNG up to 10 MiB; product files have an allowlist and 50 MiB limit. Owner/admin and entitlement-based Storage policies exist. Current live Storage object count is zero.
- Live schema migration inventory contains migrations through `20261223005002_harden_public_function_default_privileges`, including the two production RPC ACL/default-privilege hardening migrations.
- Live database counts at this review: 2 Auth users, 1 confirmed email, 1 user with a recorded login, 0 users with a recorded recovery email, 0 Storage objects, 0 orders, 0 products. These counts do not prove a complete Auth lifecycle. Do not assume the two Auth users are disposable test accounts or delete them without owner confirmation.

## Gate-by-gate evidence and remaining work

| Gate | Current evidence | Status |
|---|---|---|
| Latest CI | 7 quality jobs + 1 combined refund/delivery job passed on `54aac2d` | PASS for that commit only |
| Hosted Auth signup/email confirmation | Auth logs show confirmation requests and outbound confirmation email events; one retry was rate-limited (HTTP 429), and one verification URL returned “token not found / expired” (HTTP 403). | BLOCKED: successful end-to-end confirmation on a clean synthetic account not proven |
| Hosted Auth login/logout/recovery | One successful password-token request (HTTP 200) is present in logs. Logout and password-recovery completion are not evidenced by live logs. | BLOCKED: full lifecycle and role-isolation matrix not proven |
| Clean deployed Desktop/Mobile journeys | Local Playwright CI covers both viewport sizes and all six branch routes, but uses mocked Supabase and the branch is not deployed. | BLOCKED: real deployed branch journeys not run |
| Private Storage | Private bucket flags and RLS policies verified; zero objects exist. Browser upload/download and adversarial cross-user access cannot be proven with no objects/test JWTs. Server-side byte-signature validation is still absent. | PARTIAL; digital delivery must remain disabled |
| Backup/restore | No backup artifact, off-site copy, restore target, or restore verification evidence is present. Supabase docs state database backups exclude Storage object bytes; Storage requires separate export/restore. | BLOCKED |
| Independent Security/Accounting review | Existing source review and disposable PostgreSQL tests are available; these are not an independent third-party review. | BLOCKED: external reviewer sign-off required |
| Monitoring/incident/rollback | Live log stream is readable. No evidence of alert routing, owner/on-call contact, tested restore/rollback, or incident exercise is recorded. | BLOCKED |
| Legal/privacy | Relevant Bangladesh legal instruments and issues are identified below. No qualified local lawyer/tax adviser has signed off the operating model, policy wording, tax status, or data-transfer/retention basis. | BLOCKED |

## Live Supabase findings

1. **Leaked Password Protection is disabled.** Supabase Security Advisor reports `auth_leaked_password_protection`. Enable it in Authentication password-security settings, then re-check the advisor. This setting cannot be changed through the available connected project tools in this workflow; no live setting was changed.
2. **Fourteen authenticated-callable SECURITY DEFINER warnings are expected for the reviewed app RPC allowlist.** Their ACLs were rechecked as above. Their function bodies and authorization boundaries are covered in the existing function-by-function review.
3. **Two multiple-permissive-policy warnings** exist on `account_lifecycle_requests`: owner/admin INSERT and owner/admin UPDATE policy pairs. Read-only policy inspection confirms the owner INSERT is restricted to the caller's own deletion/reactivation request and the admin INSERT to admin status-change records; owner UPDATE is limited to cancelling the caller's own deletion request, and admin UPDATE requires `is_admin()`. This is a performance/linter warning, not evidence to remove one policy without a regression-tested rewrite.
4. **Auth operational log observations:** confirmation messages were emitted from Supabase's default sender `noreply@mail.app.supabase.io`; a repeat signup/confirmation attempt hit the 24-second email rate limit; an old/invalid confirmation link produced 403; one password login request returned 200. These observations do not establish a successful current clean-account lifecycle.
5. **Deprecation warnings:** Auth logs report unsupported `GOTRUE_JWT_DEFAULT_GROUP_NAME` and `GOTRUE_JWT_ADMIN_GROUP_NAME`. Review/remove obsolete environment variables through the project owner dashboard; no configuration was changed here.
6. **Storage:** private bucket settings and policies were read. There are no uploaded objects to perform byte-level or cross-user object-access tests against.

## Required Auth test protocol (synthetic accounts only)

Run only after the owner confirms two disposable test mailboxes are available and email sending is configured. Never use real customer accounts or expose passwords/tokens in logs.

- Register a fresh customer account; verify exactly one profile is created with default `customer` role and no elevated role.
- Receive a new confirmation email, open the newest link once, confirm it succeeds, and confirm a second use is rejected safely.
- Sign in, refresh, navigate between all routes, and verify the session persists only as intended.
- Sign out; verify protected actions and user-only data are no longer available.
- Request password recovery, open the newest link, set a new password, confirm the old password fails and the new password succeeds.
- Test duplicate signup, wrong password, rate limiting, expired link, and unconfirmed login.
- Verify two customer identities cannot read each other's profile, orders, lifecycle requests, seller documents, or files.
- Verify a customer cannot gain seller/admin status from editable user metadata or stale JWT claims.
- Verify admin-only pages/RPCs remain denied to customers and inactive accounts.
- Delete only the disposable accounts after evidence capture, and only after confirming no linked financial records.

## Private Storage test protocol

Use two disposable seller accounts, one customer, and one admin, plus non-sensitive fixture files.

- Upload allowed PDF/JPEG/PNG seller evidence to the exact owner/application path; reject wrong owner, wrong application ID, pending-state mismatch, oversized file, and disallowed MIME.
- Confirm a different seller and ordinary customer cannot list, read, overwrite, or delete seller evidence; confirm admin read is audited.
- Attempt MIME spoofing (e.g. executable/script renamed as PDF), truncated files, polyglots, and mismatched declared size. The server must inspect file signatures/content, not trust browser MIME or Storage metadata alone.
- For product files, verify owner upload/update/delete only for their own eligible draft/pending/rejected listing; deny another seller, inactive seller, published listing overwrite, and arbitrary path traversal.
- Verify anonymous access is denied and customer download is granted only for a verified paid order and the exact entitled order item; test partial refund revokes only the refunded item.
- Keep file transfer disabled until server-side byte-signature validation, signed URL expiry, download authorization, rate limiting, and audit logging pass.

## Backup and restore protocol

Current project plan/settings and a completed restore are not evidenced in this review. Supabase's official backup documentation says Free-plan projects should export with the CLI and keep off-site backups; database backups do not contain Storage object bytes. A restore to the production project is destructive and is not authorized by this checklist.

1. Confirm current plan and available backup options in Supabase Dashboard. Do not enable a paid add-on or create a paid branch without cost approval.
2. Use a local trusted machine with current Supabase CLI and Docker. Obtain the database connection string from the Dashboard; never put it in GitHub, this repository, chat, or shell command history.
3. Export roles, schema, and data separately using the current CLI documentation. Keep encrypted copies off-site and record SHA-256 hashes. Back up Edge Function source/config, Auth settings, redirect URLs, SMTP settings, and secrets separately; never commit secrets.
4. Export Storage objects separately (the database dump contains metadata, not object bytes). At present there are zero objects, but repeat this count at backup time.
5. Restore into a separate disposable target, never the live project. Reapply extensions, safe grants/default privileges, RLS, Auth configuration, Storage buckets/policies, and functions. Do not import production secrets blindly.
6. Verify migration versions, key table row counts, constraints, indexes, function ACLs, RLS policies, storage bucket privacy, and application login/read flows. Record measured RPO/RTO and the restore timestamp.
7. Only after independent comparison and owner approval may a restore plan for production be considered.

Official guide: https://supabase.com/docs/guides/platform/backups  
CLI dump reference: https://supabase.com/docs/reference/cli/supabase-db-dump  
CLI backup/restore guide: https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore

## Monitoring and incident-response minimum

- Assign a named human owner and backup contact; define how incidents are reported and who can pause transactions.
- Configure alerts for Auth signup/confirmation failures and rate limits, repeated 401/403/429/5xx, Postgres connection/resource exhaustion, Storage denials, edge-function failures, and GitHub Actions failures.
- Review logs daily during a pilot; do not put email addresses, access tokens, passwords, signed URLs, or identity documents into alert payloads.
- Maintain an incident log with UTC time, scope, evidence, containment, customer notice decision, recovery action, and post-incident review.
- Incident containment: keep payment/refund/payout/digital delivery flags fail-closed; revoke compromised credentials/sessions; preserve audit evidence; notify affected users/regulators when legally required; do not delete logs or financial records to hide an incident.
- Rollback rehearsal must be performed on a disposable environment: restore the prior static artifact, revert application config, verify DB migration rollback/forward-only recovery strategy, and prove data recovery from backup. Do not blindly roll back financial ledger migrations.
- No alerting integration or rollback rehearsal was performed in this review; a readable log stream alone is not monitoring.

## Bangladesh legal/privacy review items for qualified counsel

This is an issue-spotting checklist, not a legal opinion or a determination that TakiyaHub complies.

- **Digital Commerce Operation Guidelines 2021 (Bangladesh Gazette):** verify business identity/registration and displayed identifier; Bengali terms and conditions; seller agreements and identity records; clear price, delivery, return/refund and complaint channels; complaint handling timelines; transaction record retention; prohibited product/service controls. Official Gazette: https://www.dpp.gov.bd/upload_file/gazettes/40432_35501.pdf
- **Consumers' Right Protection Act 2009:** review marketplace/seller liability, misleading claims, complaints, remedies, and refund representations. Official government-hosted text: https://objectstorage.ap-dcc-gazipur-1.oraclecloud15.com/n/axvjbnqprylg/b/V2Ministry/o/office-dncrp-chittagongdiv/2024/12/87d21d2e58f14326903463cf9eb26738.pdf
- **Personal Data Protection Act 2026 (Act No. 63 of 2026):** review lawful basis and clear consent, purpose limitation, data-subject rights, processor/vendor contracts, retention/deletion, security safeguards, breach response, and any cross-border transfer requirements. Official Gazette listing: https://www.dpp.gov.bd/bgpress/bangla/index.php/document/extraordinary_gazettes_monthly/2026-04-02
- **Tax/business setup:** confirm appropriate trade licence, TIN, VAT/BIN or turnover-tax enlistment, DBID/UBID/PRA applicability, company/sole-proprietor status, invoicing and tax records with the relevant authority/adviser. Do not infer tax treatment from generic online summaries.
- **Payment and money movement:** no wallet, stored value, escrow, payment acceptance, refunds, or seller transfers until a Bangladesh Bank-authorized provider and counsel confirm the exact regulated model and contracts.
- **Privacy notice and consent:** publish a Bengali-first notice that names data collected (including seller identity documents), purpose, retention, hosting location, subprocessors, recipients, cross-border flows, user rights/contact, cookies/analytics, and complaint route. Obtain affirmative consent where required.
- **Seller document retention:** define restricted access, encryption, retention schedule, deletion workflow, and legal hold; never expose NID/identity documents in public buckets or logs.
- **Independent sign-off:** obtain a dated written review from a Bangladesh-qualified lawyer and tax adviser for the actual operating entity, location, product categories, payment model, and live policy wording.

Official law references:
- Bangladesh Gazette — Digital Commerce Operation Guidelines 2021: https://www.dpp.gov.bd/upload_file/gazettes/40432_35501.pdf
- Bangladesh Government Press — Personal Data Protection Act 2026 listing: https://www.dpp.gov.bd/bgpress/bangla/index.php/document/extraordinary_gazettes_monthly/2026-04-02
- BIDA trade-licence FAQ: https://investbangladesh.gov.bd/faq

## Owner-only / external dependencies before release

- Owner: enable leaked-password protection; verify email provider/custom SMTP and allowed redirect URLs; confirm the two existing Auth users are known and authorized.
- Owner: provide/confirm two disposable test mailboxes and approve a non-production test window. No credentials should be shared in chat.
- Owner: arrange a trusted backup destination and a separate restore target; approve any paid service only after seeing its price.
- External independent reviewer: sign off on security and accounting, including Seller NET allocation, refund deltas, payout maker-checker, and ledger reconciliation.
- Bangladesh-qualified lawyer/tax adviser: sign off on business, consumer, privacy, data transfer, and tax obligations.
- Owner: authorize any production setting/schema changes, merge, or deploy separately.

**Release decision:** all remaining unverified items stay BLOCKED. Passing CI, read-only ACL checks, private bucket settings, and source-level tests are valuable evidence but do not substitute for real Auth, Storage, restore, independent review, operational rehearsal, or legal sign-off.
