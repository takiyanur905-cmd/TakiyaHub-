# Forward-only reconciliation plan for Main — 2026-12-21

**Status:** Engineering plan only; not an executable migration.
**Target:** TakiyaHub Main project `botosranvfrifjfudbtc`.
**Working branch:** `finance-settlement-main-schema`.
**Production boundary:** No Main SQL/DDL, migration history, merge, or deployment changes are authorized or performed.

## 1. Verified starting facts

- Main has 30 applied migration records; latest is `20261221080926_product_storage_mime_allowlist`.
- Main's first 16 records are the Takiya-specific game/wallet/referral foundation and cleanup lineage. Exact SQL for these records has not been recovered.
- Main records the profile-grant and seller-legal-document changes at `20261220230351` and `20261220233145`.
- The two latest Main source files have been recovered from the seller-payable branch, but they are already applied on Main and must not be replayed there.
- Active PR #5 now has a forward-only refund migration named `20261221100000_order_refund_lifecycle.sql`, strictly after Main's latest applied version `20261221080926`. The old colliding draft version `20261220001100` was removed.
- The old `foundation/core-platform` lineage is a different schema/workflow model and is not an interchangeable source.

## 2. Do not do these things

- Do not run the active PR's 001–011 sequence against Main.
- Do not replay the recovered Seller NET or Storage migrations against Main; their versions are already applied.
- Do not invent or reverse-engineer the missing first 16 migration files from current live objects and label them as original history.
- Do not use the separate `foundation/core-platform` lineage or quarantined legacy SQL as replacements.
- Do not insert/update/delete rows in Supabase's migration ledger to force alignment.
- The migration version has now been reconciled against Main's latest ledger; keep the version fixed at `20261221100000` unless a fresh live ledger read shows a later applied version.
- Do not merge PR #5 or deploy while the release gate is blocked.

## 3. Forward-only path

### Phase A — preserve provenance
1. Keep the 30-entry Main ledger as the authoritative applied-history record.
2. Keep recovered source commits and the Storage `REVIEW DRAFT ONLY` discrepancy explicitly documented.
3. Keep missing legacy SQL marked as unavailable; do not claim exact historical replay.

### Phase B — build a trustworthy disposable baseline

**Progress (2026-12-21):** A read-only catalog fingerprint query and captured Main snapshot are committed at `scripts/capture-main-catalog-fingerprint.sql` and `docs/MAIN_CATALOG_SNAPSHOT_2026-12-21.md`. A disposable marketplace compatibility fixture is now assembled from canonical migrations 001–010 plus four recovered Main-specific source files in `supabase/tests/fixtures/main_catalog_compatibility/`. CI run `50831739385` passed all five jobs on commit `fcc9007b588c9aff38ee9893e2ef93d9da5b74e6`: captured catalog assertions, payment/Seller NET, seller payout, refund lifecycle, item-level download entitlement, and concurrent refund/payout settlement. This is a strong current-marketplace compatibility test, not a full Main history replay or full hosted-Supabase export.

Choose one of two evidence-backed inputs:
- **Preferred:** a Supabase backup/export tied to this exact Main project and captured at a known migration version, with its migration ledger and schema/data provenance.
- **Alternative:** a catalog-derived disposable compatibility fixture generated from reviewed Main schema definitions and explicitly labelled as a schema snapshot, not a historical migration replay.

The fixture must preserve relevant Main definitions for profiles/roles, orders/order_items, payment_records, ledger accounts/transactions/entries, seller payout requests/events, Storage policies/helpers, triggers, constraints, grants, and RLS. Document any object/data omitted from the fixture. A fixture built from live catalog definitions can test forward compatibility but cannot prove the missing historical SQL replays.

### Phase C — resolve migration ordering
1. Treat Main's latest applied version `20261221080926` as the lower bound for any new forward-only migration.
2. Confirm the forward-only version `20261221100000` remains later than Main's latest ledger immediately before any separately approved rollout. Do not restore the old `20261220001100` version.
3. Keep already-applied Main versions unchanged. Do not rename or replay the two recovered Main migrations.
4. Reconcile the refund migration's dependencies with the exact Main objects and the recovered Seller NET/Storage source effects.
5. Update the migration inventory checker, CI glob/order, release assertions, concurrency scripts, documentation, and PR description atomically with the new migration filename.
6. Confirm no duplicate migration versions exist across the final canonical migration directory.

### Phase D — required disposable release tests
- Apply the agreed forward-only refund migration to the Main-shaped fixture.
- Verify request caps per order item and remaining captured payment balance.
- Verify separate buyer requests per product and settled-only download revocation for the refunded item.
- Verify non-refunded items retain entitlement after a partial refund.
- Verify Largest Remainder allocation, all positive original payment-credit components, cumulative partial-refund deltas, and immutable original payment journal.
- Verify negative Seller Payable after prior payout, future earnings debt recovery, and approved/requested payout reservation protection.
- Verify provider reference idempotency and competing settlement concurrency.
- Verify buyer/admin RLS, authenticated approver/confirmer separation, service-role-only provider settlement, and append-only audit history.
- Verify Storage private-bucket policies and MIME allowlist against the reviewed Main baseline.
- Run the entire relevant CI suite on the exact final PR HEAD and record that commit SHA.

### Phase E — independent release decision
Only after the disposable fixture and all tests pass: request independent security review, verify real provider/refund integration and signed webhook handling, and separately obtain explicit authorization for any production rollout. Browser tests of deployed auth, customer refund, admin review, and private downloads remain required after an approved deployment.

## 4. Current disposition

**Phase B compatibility fixture passed; exact historical replay remains blocked.** No trusted backup/export is exposed through the currently connected tool surface, and the exact first 16 historical SQL sources remain unavailable. The disposable marketplace fixture now covers the current 14 public marketplace tables, 22 public policies, key function ACLs/definitions, seller legal documents, Seller NET, payout controls, private Storage, and refund lifecycle. All five CI jobs passed on the latest tested code commit. It still omits legacy game/wallet history, hosted Supabase internal schemas, production data, and some role/ownership details; do not call it a full Main replay. PR #5 remains Draft and unmerged pending migration re-versioning, independent security review, frontend/external browser smoke tests, and explicit release approval.

This plan is not permission to change Main, merge, deploy, or initiate payments.