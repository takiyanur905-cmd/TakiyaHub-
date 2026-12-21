# Current TakiyaHub live release status — 2026-12-21

This is the current source of truth for primary Supabase project `botosranvfrifjfudbtc`. It supersedes earlier audit notes.

## Primary project

- Project: TakiyaHub; PostgreSQL 17.12; status ACTIVE_HEALTHY; Free plan.
- Live migration history now contains 31 entries.
- Marketplace migrations 001–012 were already applied before this work.
- Live migration 013 `20261221080816_seller_net_payable_accounting` was applied and verified during this session.
- Live product Storage migration `20261221080926_product_storage_mime_allowlist` was applied and verified during this session.
- No production Auth users, orders, payment records, ledger transactions, ledger entries, product files, or Storage objects exist. Ledger account rows increased from 5 to 6 because account 2200 was added.

## Migration 013 verification

- Account 2200 exists as active BDT liability.
- `record_verified_order_payment` now uses the owner-approved 0% commission contract: captured gross is Seller NET payable; it is not Marketplace revenue.
- Function EXECUTE: service_role = true; authenticated = false; anon = false.
- No orders or payments existed, so no financial rows were changed and no real payment posting was performed.
- Targeted compensation rollback and pre-change inventory are stored in:
  - `supabase/ops/rollback/20261221080816_restore_previous_payment_posting.sql`
  - `docs/live-snapshots/PRIMARY_LIVE_PRE_MIGRATION_013_2026-12-21.md`

## Product Storage MIME migration verification

- `takiya-product-files` remains private, 50 MiB, and now has 14 allowed MIME types.
- `product_files_mime_type_allowlist` is present and validated.
- Product-file rows and Storage objects remain 0.
- MIME allowlisting does not inspect file bytes or content signatures. Product upload/download remains disabled until server-side signature validation and real private Storage tests pass.
- Targeted compensation rollback and metadata snapshot:
  - `supabase/ops/rollback/product_storage_mime_allowlist.sql`
  - `docs/live-snapshots/PRODUCT_STORAGE_PRE_MIME_ALLOWLIST_2026-12-21.md`

## Refund schema — deliberately not applied

The refund SQL remains a review draft. It references delivery-evidence objects that are not yet deployed:
- `order_items.delivery_type_snapshot`
- `public.digital_access_grants`
- `public.service_delivery_events`

Applying the draft as-is would fail. The completion RPC also must remain non-executable until real provider execution, evidence verification and accounting reconciliation are independently released. Customer and Admin refund UI remains fail-closed by `REFUND_REQUESTS_ENABLED=false`; refund completion remains disabled.

The combined delivery/refund draft is not a canonical migration and has not been applied. CI now includes `scripts/check-combined-refund-delivery-draft.js`; fresh CI evidence for the latest head is still pending. No refund request, refund completion, payout settlement, or money movement has occurred.

## Security Advisor

- No Critical security findings were returned after the two migrations.
- 14 existing SECURITY DEFINER warnings remain for authenticated-callable functions. These require independent review; do not blanket-revoke or disable them without understanding each RPC's access contract.
- No hosted Auth users exist, so real JWT/session tests have not been performed.

## Current code branch and CI

- Open PR (Ready for Review, not merged): [#4 — TakiyaHub Marketplace: Seller NET accounting and release gates](https://github.com/takiyanur905-cmd/TakiyaHub-/pull/4)
- Branch: `fix/seller-payable-net-earnings`
- Applied Live migration filenames have been aligned with the actual migration-history versions.
- The new fail-closed Refund UI guard and current release documentation require the latest branch CI run to complete before merge.

## Remaining release blockers

1. Resolve and independently review the delivery-evidence dependency before preparing a self-contained refund migration.
2. Remove or hard-disable any refund completion RPC until provider execution and proof verification are available.
3. Real hosted Auth/email/JWT tests with controlled customer, seller and Admin accounts.
4. Real private Storage upload/download tests plus server-side content-signature validation.
5. Independent external security/accounting review of SECURITY DEFINER RPCs and Seller NET/refund/payout reconciliation.
6. Provider contract confirmation, sandbox integration, signed webhook/idempotency/replay tests, chargeback/refund handling and payout reconciliation.
7. Confirm the real frontend deployment URL and Render auto-deploy behavior; then run external browser smoke tests.
8. Maintain a full off-site database backup. This project is Free plan; Supabase recommends manual logical exports for Free projects. The snapshots above are targeted rollback evidence, not a full database backup.

## Release decision

**NOT RELEASED.** The two approved, reversible schema changes above are applied and verified. No Auth-user creation, provider connection, paid service, frontend deployment, refund execution, payout settlement, or money movement has occurred. Do not enable live payments until all applicable gates pass and independent sign-off is recorded.
