# TakiyaHub — CI Test Evidence Archive

**Archive date:** 2026-12-25  
**Purpose:** Preserve successful automated test evidence for release planning. This archive does not itself authorize or prove a production release.

## Latest verified CI — PR #123

- **PR:** https://github.com/takiyanur905-cmd/TakiyaHub-/pull/123
- **Branch:** `fix/digital-file-text-validation-2026-12-25`
- **Head commit tested:** `45a862386bfd6f665fca0ad28698590c186e0185`
- **Quality CI run:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51770385521
- **Result:** 9/9 jobs succeeded.
- **Combined runtime run:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51770385576
- **Result:** `combined-refund-delivery-postgres-test` succeeded.

### Successful jobs in run 51770385521

1. `migration-release-gate`
2. `browser-smoke`
3. `full-schema-postgres-release-gate`
4. `digital-delivery-release-gate`
5. `payout-maker-checker-postgres-test`
6. `seller-net-payable-postgres-test`
7. `staging-payout-maker-checker-draft-test`
8. `refund-release-gate`
9. `static-checks`

## Earlier CI evidence

### PR #122 — run 51766756581

- **Run:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51766756581
- **Result recorded:** 9/9 jobs succeeded.
- Jobs included migration, static checks, payout maker-checker, full-schema PostgreSQL, digital-delivery, browser smoke, seller net payable, and refund release-gate tests.

### Earlier PR #123 run — 51763820641

- **Run:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51763820641
- **Result recorded:** 9/9 jobs succeeded.

## Additional Pages workflow

- **Run:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51344431788
- **Scope:** Pages artifact validation/upload/deployment workflow.
- **Important limitation:** This result is not evidence that hosted Supabase Auth, Storage, or Edge Function runtime behavior was tested successfully.

## Coverage recorded by the automated test suite

The available CI evidence includes checks for:

- SECURITY DEFINER RPC execute permissions and authorization boundaries (including a 14-RPC authorization matrix and authenticated RPC boundary checks).
- Server-only worker access isolation.
- Full schema and migration release checks.
- Refund item-level partial-refund concurrency behavior.
- Digital file validation evidence registration and stale-evidence rejection.
- Submitted digital-product immutability and publication preconditions.
- Product Storage ownership/entitlement behavior using test mocks.
- Seller net payable and commission cumulative-delta regression cases.
- Account lifecycle and browser navigation/authentication smoke flows.

## Limitations — do not treat these as passed

- The PostgreSQL release tests ran in disposable CI PostgreSQL environments; they are **not** proof of a separate real Supabase Staging environment.
- No separate Supabase Staging project/branch had been created or verified as of this archive date.
- Browser smoke tests use Supabase Auth mocks. Storage-related tests use mocks, not live Supabase Storage.
- Browser smoke coverage includes a refund panel check; it does not prove end-to-end live payment-provider processing.
- Digital file validation tests do not constitute malware scanning or independent malware certification.
- The Digital Delivery transfer/download feature remains disabled pending its complete release gate and live-environment verification.
- Refund completion and Digital Delivery must remain disabled until each feature's own complete Release Gate passes.
- No independent third-party security audit/certification has been completed.

## Release handling

- Preserve the successful run URLs and tested commit SHAs when adding future evidence.
- A passing CI run applies to the exact commit tested; new commits require their own relevant checks.
- Keep CI evidence, real Staging evidence, independent security review, and production verification as separate evidence categories.
- This archive is documentation only. It does not merge pull requests, deploy code, alter the live database, or enable Refund/Digital Delivery.


## PR #124 — PortPos backend draft and latest verified checks (2026-12-25)

- **PR:** https://github.com/takiyanur905-cmd/TakiyaHub-/pull/124
- **Branch:** `feat/portpos-payment-backend-draft-2026-12-25`
- **Latest head commit:** `78886fe8fa52933c8f7962d68478f1a37e9a7a19`
- **PR state at archive update:** Open and Draft; not merged.

### Fully successful run set on commit 9fc5223

- **Tested commit:** `9fc5223e577e8a25fd4798d908c21b5fe7010f84`
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774683887 — completed successfully (all 9 jobs).
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774683893 — succeeded.
- **PortPos backend checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774683942 — succeeded.

### Latest commit 78886fe — verified and pending separately

- **Tested commit:** `78886fe8fa52933c8f7962d68478f1a37e9a7a19`
- **PortPos backend checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774926644 — succeeded; `portpos-edge-function` job passed. This run includes the added invoice/IPN race-outcome helper tests.
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774926658 — still running when this archive entry was written. Completed PASS jobs: `static-checks`, `refund-release-gate`, `migration-release-gate`, `digital-delivery-release-gate`. Pending: `seller-net-payable-postgres-test`, `payout-maker-checker-postgres-test`, `full-schema-postgres-release-gate`, `staging-payout-maker-checker-draft-test`, `browser-smoke`.
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774926634 — still running when this archive entry was written; not recorded as passed.

### Scope and limitations for PR #124

- The PortPos test workflow validates Deno/TypeScript and helper tests; it is not a real PortPos sandbox payment round-trip.
- No merchant credentials, provider onboarding approval, or live payment was used in these CI runs.
- Passing CI does not enable payment processing, refund completion, or digital delivery in production.
- PR #124 remains Draft and unmerged. No deployment or live database change is represented by this evidence.


## Superseding CI results — PR #124 and digital upload PRs (2026-12-25)

### PR #124 — PortPos backend draft, exact head 78886fe

- **Tested commit:** `78886fe8fa52933c8f7962d68478f1a37e9a7a19`
- **PortPos backend checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774926644 — succeeded.
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774926658 — succeeded.
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51774926634 — succeeded.
- This supersedes the earlier “still running” status above for the same exact head.
- Still not launch-ready: no PortPos sandbox credentials or merchant approval, no provider round-trip, no hosted migration, and no deployed Edge Function/secrets.

### PR #122 — trusted seller upload, exact head ff2159e

- **Tested commit:** `ff2159ef5b4f62df937ed20aa8624af95191e4cb`
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51766764733 — succeeded.
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51766764642 — succeeded.

### PR #123 — hardened digital text/CSV validation, exact head 45a8623

- **Tested commit:** `45a862386bfd6f665fca0ad28698590c186e0185`
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51770385521 — succeeded (9/9 jobs).
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51770385576 — succeeded.

### PR #125 — Bengali Marketplace policy pages, exact head 99df5b1

- **PR:** https://github.com/takiyanur905-cmd/TakiyaHub-/pull/125
- **Tested commit:** `99df5b159885098381a24e2839bda2f163168979`
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51777792559 — succeeded (9/9 jobs).
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51777792601 — succeeded.
- PR remains open and Draft. User-provided business details are not independently verified against official records.

### Shared boundaries

- These are exact-commit CI results using disposable PostgreSQL and mocked browser/hosted-service boundaries where described above.
- They do not prove hosted Supabase Auth/Storage/Edge Function behavior or a successful PortPos sandbox/live transaction.
- No PR was merged, no deployment or live database mutation was performed, and Refund Completion/Digital Delivery remain disabled.


## PR #124 — latest bounded-request and amount-boundary patch (2026-12-25)

- **PR:** https://github.com/takiyanur905-cmd/TakiyaHub-/pull/124
- **Branch:** `feat/portpos-payment-backend-draft-2026-12-25`
- **Exact tested head:** `f15fb2d65ef351d27efd922883098870f6e08b63`
- **PortPos backend checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51778400059 — completed successfully.
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51778400009 — all 9/9 jobs succeeded: refund-release-gate, staging-payout-maker-checker-draft-test, full-schema-postgres-release-gate, migration-release-gate, payout-maker-checker-postgres-test, static-checks, digital-delivery-release-gate, browser-smoke, seller-net-payable-postgres-test.
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51778399979 — combined-refund-delivery-postgres-test succeeded.
- Changes covered in this head include bounded 16 KiB invoice-create JSON body parsing, strict UTF-8/object JSON parsing tests, and PortPos minimum/maximum amount boundary validation tests.
- **PR remains open and Draft; not merged or deployed.**
- These checks use CI environments and do not establish a real PortPos sandbox transaction, merchant approval, hosted Supabase behavior, or production readiness. No provider credentials/secrets or live database changes were used.

## PR #122 — trusted seller upload wording and complete CI rerun (2026-12-25)

- **PR:** https://github.com/takiyanur905-cmd/TakiyaHub-/pull/122
- **Branch:** `batch2/digital-products-marketplace-current-main-2026-12-25`
- **Exact tested head:** `b0da96691082730f1f8e76a5b7f24daf91694909`
- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51779605861 — all 9/9 jobs succeeded: payout-maker-checker-postgres-test, full-schema-postgres-release-gate, migration-release-gate, static-checks, refund-release-gate, digital-delivery-release-gate, browser-smoke, seller-net-payable-postgres-test, staging-payout-maker-checker-draft-test.
- This head also corrects the Bengali Help/FAQ wording: approved sellers may upload files to Draft listings for server-side validation; buyer downloads remain disabled pending entitlement and delivery Release Gates.
- PR remains open and Draft; no merge, deployment, hosted Storage test, or live database change occurred.
- CI uses disposable PostgreSQL and repository smoke tests; it does not prove hosted Supabase Storage or production seller uploads.


## Combined integration PR #126 — trusted digital uploads + PortPos checkout (2026-12-25)

- **PR:** https://github.com/takiyanur905-cmd/TakiyaHub-/pull/126
- **Branch:** `integration/digital-upload-portpos-2026-12-25`
- **Exact tested head:** `eef138accd60141476f127db2babc1b568688a86`

### Exact-head automated results

- **Quality checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51780317554 — all 9/9 jobs succeeded:
  - `static-checks`
  - `digital-delivery-release-gate`
  - `refund-release-gate`
  - `full-schema-postgres-release-gate`
  - `staging-payout-maker-checker-draft-test`
  - `payout-maker-checker-postgres-test`
  - `seller-net-payable-postgres-test`
  - `migration-release-gate`
  - `browser-smoke`
- **Combined refund/delivery draft runtime:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51780317517 — `combined-refund-delivery-postgres-test` succeeded.
- **PortPos backend checks:** https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51780317523 — `portpos-edge-function` succeeded; Deno type-check and helper tests passed.

### Integration coverage and boundaries

- The integration preserves PR #122 trusted seller file validation and PR #124 PortPos server-side invoice/IPN verification.
- Frontend JavaScript syntax, DOM references, desktop/mobile browser smoke, full disposable PostgreSQL schema, migration inventory, payout, refund and digital-delivery fail-closed checks passed.
- `DIGITAL_FILE_TRANSFER_ENABLED` remains `false`; Refund Completion and payout settlement remain disabled.
- PortPos payment-attempt SQL remains under `supabase/ops/drafts/`, not an active migration.
- No PortPos credentials, merchant approval, sandbox API round-trip, hosted Supabase Auth/Storage test, live migration, Edge Function deployment, or production deployment was performed.
- PR #126 remains open and Draft. No merge or production change is authorized by this CI evidence.
