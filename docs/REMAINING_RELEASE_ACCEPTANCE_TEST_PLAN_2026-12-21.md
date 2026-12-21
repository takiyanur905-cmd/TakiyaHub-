# Remaining Release Acceptance Test Plan — 2026-12-21

## Current automated status

Latest workflow run: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50668249793

All five GitHub Actions jobs passed:
- static-checks
- migration-release-gate
- payout-maker-checker-postgres-test
- full-schema-postgres-release-gate
- staging-payout-maker-checker-draft-test

These are repository checks and disposable PostgreSQL tests. They do not prove the live Supabase projects match the Main migrations, that real Supabase JWT/RLS behaves identically, or that external money movement works.

## Remaining release test packages

### Package 1 — Canonical live Supabase schema and Auth/RLS (4 checks)
1. Select and document the canonical target project and prove its current schema/version without writes.
2. Compare live tables, columns, enum types, constraints, indexes, policies, functions, and grants against the reviewed Main migration inventory.
3. In an isolated Supabase test project, test anonymous/customer/seller/inactive-admin/active-admin JWT identities against privileged RPCs and row-level policies.
4. Verify sign-up, sign-in, refresh, password recovery, profile lifecycle, logout, and immediate loss of Admin UI privileges after logout/deactivation.

**Gate:** no production migration until schema crosswalk, backup/rollback plan, and isolated runtime tests pass. No project may be reset or deleted as a shortcut.

### Package 2 — Browser role and Admin workflow (4 checks)
5. Customer and seller cannot open or execute Admin operations, even by direct RPC invocation.
6. Active Admin can review seller applications and product listings; invalid/replayed requests fail safely.
7. Admin order queue supports only permitted order transitions; each transition produces exactly one actor-attributed audit event.
8. Inactive Admin, expired session, refreshed session, and logout states correctly hide/deny Admin actions; errors and queue refreshes are safe.

**Gate:** replace the hardcoded demo-only `admin.html` assumption with verified operational UI behavior. The demo prototype must not be presented as a live Admin console.

### Package 3 — Private digital Storage runtime (4 checks)
9. Active seller uploads only into their own product-scoped path and allowed bucket.
10. Inactive seller, customer, and another seller cannot upload, overwrite, delete, or read unauthorized objects.
11. Listing approval fails if the real private Storage object is absent, mismatched, or metadata-spoofed.
12. Entitled buyer can obtain a short-lived download; non-buyer, unpaid order, wrong product, expired entitlement, exhausted download limit, and expired signed URL are denied.

**Gate:** keep digital file transfer disabled until runtime tests pass and CORS is restricted to the canonical frontend origin.

### Package 4 — Refund, payment and seller payout provider (4 checks)
13. Owner-approved full/partial refund policy defines seller liability, commission reversal, fees, already-paid seller earnings, and negative-balance handling.
14. Provider payment capture and refund callbacks are signature-verified, idempotent, amount/currency-bound, and safe under retries and concurrency.
15. Seller payout provider confirms marketplace/business eligibility, beneficiary validation, transfer status, failure/reversal handling, and verifiable transfer references.
16. End-to-end sandbox test reconciles captured payment, commission, seller payable, partial/full refund, approved payout, completed transfer, and balanced ledger journals.

**Gate:** do not enable real payments, refunds, or automated payouts until provider eligibility and sandbox reconciliation are proven. Existing settlement RPC records a completed external transfer; it does not itself send money.

## Count and release rule

There are **16 acceptance checks grouped into 4 packages**. Some checks can be combined in one test session; the number is a test checklist, not a promise of exactly 16 individual test runs.

The five CI jobs already passing are not counted again. A package closes only when its evidence is recorded. If a test exposes a defect, fix it and rerun the affected checks before closing the package.

## Current safety boundary

- No live migration, production data write, project deletion/reset, paid service, payment, refund, or payout was performed by this plan.
- Supabase project selection and any new authorization must be explicit. Do not ask for or store passwords, OTPs, service-role keys, or provider secrets in chat.
- Keep `PAYOUT_SETTLEMENT_ENABLED=false` and `DIGITAL_FILE_TRANSFER_ENABLED=false` until their respective gates pass.


## CI evidence refresh — PR head 406066d (2026-12-21)

The automated repository gates listed above have since been expanded and rerun on exact PR head `406066d1aa0545f7d79a5b07f1a36a4cdbf7d481`:

- [Quality workflow 50788928150](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50788928150): all seven jobs passed, including full-schema PostgreSQL Release Gate, exact SECURITY DEFINER signature/ACL checks, Seller NET payable, payout maker-checker, Staging payout draft, browser smoke, static checks, and migration inventory.
- [Combined refund/delivery workflow 50788928467](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50788928467): passed, including item-level refund reservation concurrency and confirmation that refund completion remains disabled and browser-denied.
- Branch migrations 015 and 016 were applied only to disposable CI databases. They are not approved/applied production migrations.

The remaining packages below are external/live acceptance work and are **not** satisfied by green CI. Preserve the four-package checklist; do not count automated CI as evidence for hosted Auth, real Storage, provider money movement, external browser deployment, backup/restore, or independent review.

## Current execution boundary

No new hosted Auth identities, live Storage uploads, production migration, paid service, provider connection, payment/refund/payout, or deployment is authorized by a generic request to continue repository work. Those steps require the relevant explicit owner approval and, where needed, user-provided controlled test accounts or provider credentials through secure configuration—not chat.
