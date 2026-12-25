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
