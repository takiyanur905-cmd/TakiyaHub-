# Main Database Reconciliation — Forward-only Refund Migration 20261221100000

**Status:** Read-only comparison completed; no live database changes made.
**Target:** TakiyaHub Main project only. Staging is not a source for this migration.

## Verified live migration history

The Main project currently has these marketplace migrations after the branch's baseline migration 010:

- `20261221080816_seller_net_payable_accounting`
- `20261221080926_product_storage_mime_allowlist`

The live history also contains earlier Takiya-specific foundation, wallet, referral, profile and cleanup migrations before marketplace migration 001. Therefore the branch CI sequence (001–011 on an empty disposable PostgreSQL database) is not by itself proof that 011 is safe against the live Main database.

## Live schema facts observed read-only

- `orders.status` includes the terminal `refunded` value.
- `payment_records.status` is text; live default is `verified`.
- Live payment records contain `id, order_id, provider, provider_reference, amount_minor, currency, status, verified_at, created_at`.
- Seller payable accounts use `ledger_accounts.seller_id`; ledger entries use integer minor-unit debit/credit columns.
- Live `seller_payout_requests` already contains maker-checker columns: `approved_by/at`, `rejected_by/at`, `rejection_reason`, and `paid_by`.
- Live `seller_payout_events` exists with immutable audit actor and transfer fields.
- The expected payment and payout RPCs exist as SECURITY DEFINER functions with empty search_path.

## Compatibility questions that must be resolved before applying 011

1. **Payment journal shape after seller-net accounting — concrete difference found:** the live `record_verified_order_payment` body currently credits seller-specific liability accounts and the retained-liability account `2200`; it does not credit a commission-revenue account `4000`. The current live function also enforces `p_commission_minor = p_amount_minor` as its zero-commission policy and allocates that full Seller NET among sellers. The initial refund draft selected seller payable credits plus any `4000` credits, which could omit a positive retained-liability `2200` credit if a future or alternate payment path produced one. The allocator has now been corrected to reverse **every positive credit component** in the original payment journal. Under the currently observed live zero-commission rule (`p_commission_minor = p_amount_minor`), the retained-liability residual is zero; the broader allocator also handles any nonzero retained-liability component without changing the seller's liability allocation rules. The branch runtime fixture's `4000` commission component remains useful as a separate allocation case, but is not a substitute for the live Main zero-commission policy.
2. **Payout maker-checker interaction:** confirm live payout request statuses, reserved-balance semantics, and payout journal posting are compatible with the refund lock and open-payout reservation checks. In particular, a refund must not debit funds reserved for an approved/requested payout.
3. **Payment status and entitlement — verified:** Main's payment status constraint accepts `verified`, `partially_refunded`, and `refunded`. Main's current entitlement RPC and Storage helper still require `verified`; the feature migration updates both to permit `partially_refunded` while revoking only the settled-refunded order item, matching the user's confirmed product policy.
4. **Order status semantics — verified:** `orders.status` accepts `refunded`, and the live `capture_order_status_change` trigger writes an `order_status_events` row whenever status changes. The forward-only refund migration moves the order to `refunded` only after cumulative refunds equal the captured payment, and sets an audit note containing the provider refund reference. The runtime test asserts both the terminal status and its audit event.
5. **Historical data:** inspect whether live Main contains any paid orders, payment records, ledger entries, payout requests or legacy statuses. Existing table row counts showed some ledger account seed rows; do not infer that all transaction tables are empty. Constraints must validate real rows without fabricating historical actors.
6. **Function and policy collisions:** inspect all existing refund-named objects, RLS policies, grants and triggers before applying the migration. Migration history alone does not prove no manually-created object exists.

## Required next engineering step

Build a reviewed catalog-derived disposable compatibility fixture from the current Main definitions, using `scripts/capture-main-catalog-fingerprint.sql` and `docs/MAIN_CATALOG_SNAPSHOT_2026-12-21.md` as the initial evidence. Complete the dependency closure for auth/Storage stubs, roles, grants, functions, triggers, RLS, and table definitions; then apply a newly versioned forward-only refund migration and run the full runtime suite. This is a schema compatibility fixture, not an exact historical replay. Keep all work on the existing feature branch.

The disposable test must cover:
- single-seller and multi-seller payment journals;
- Largest Remainder allocation and cumulative partial-refund deltas;
- payout-before-refund and open-payout reservation;
- negative seller payable after prior payout and future debt recovery;
- same-provider-reference idempotency and competing settlement workers;
- RLS, authenticated approver/confirmer separation, service-role-only settlement;
- payment and order status transitions and digital entitlement consequences.

## CI follow-up — service-role helper portability

The Main compatibility fixture initially lacked Supabase's `auth.jwt()` helper, which the recovered live Seller NET payment RPC uses to verify the `service_role` claim. A minimal disposable-only `auth.jwt()` stub was added to `full_schema_ci_bootstrap.sql`; the live Main schema and payment RPC were not changed. The zero-commission Seller NET test arguments and payout-balance expectations were aligned with the live Main policy, and the refund concurrency fixture was corrected. The current re-versioned branch then passed all five CI jobs.

## Release boundary

Do **not** apply migration `20261221100000` to live Main, merge the branch, deploy the frontend, or initiate provider transfers as part of this reconciliation. Those remain separate, explicitly approved release actions. No payment provider is selected or integrated.

## Second read-only catalog pass — 2026-12-21

The current Main database was inspected again through catalog-only SELECTs. No rows or schema objects were changed.

### Confirmed constraints and indexes

- `payment_records.status` has a check constraint allowing exactly `verified`, `partially_refunded`, and `refunded`. This confirms the proposed refund migration's payment status values are accepted by the live schema.
- `payment_records` enforces one currently verified payment per order and unique `(provider, provider_reference)`.
- `ledger_accounts` has a unique partial index on non-null `seller_id`, matching the one-seller-payable-account design.
- `seller_payout_requests` allows `requested`, `approved`, `rejected`, `paid`, and `cancelled`; a partial unique index permits only one `requested` or `approved` payout per seller.
- `ledger_entries` enforces one-sided positive debit/credit rows and is protected by the existing immutable-entry trigger.
- The existing `orders.capture_order_status_change` trigger is present; the earlier audit-event compatibility finding is confirmed.

### Important source-chain gap

The live Main migration history includes `20261221080816_seller_net_payable_accounting` and `20261221080926_product_storage_mime_allowlist`, but the repository's `main` branch migration directory currently ends at migration 010 and does not contain either migration file. The feature branch also does not yet contain these two original migration sources. Therefore CI cannot honestly claim to replay the exact live Main chain merely by adding guessed SQL. The exact historical sources remain unavailable. A read-only catalog fingerprint query and snapshot are now captured and executed successfully, but they are not yet a deployable fixture. A reviewed, catalog-derived disposable compatibility fixture must be built before compatibility testing can be considered complete.

### Refund fixture mismatch now made explicit

The existing full-schema refund runtime scenario uses a commission/revenue credit component, while the live Main payment RPC enforces the initial zero-commission policy and credits seller payable accounts (plus retained-liability account `2200` for any residual). These are distinct test cases. Keep the existing generalized multi-component refund test, but add a separate live-Main-shaped payment fixture using the exact observed zero-commission payment path and assert that refund allocation reverses all original positive credit components without changing seller debt or payout-reservation behavior.

### Current disposition

- Payment status constraint compatibility: **confirmed by catalog**.
- Payout status and one-open-request index compatibility: **confirmed by catalog**.
- Exact post-010 migration replay: **blocked pending original migration source recovery or a reviewed fixture**.
- Zero-commission payment/refund runtime on the branch's disposable canonical-migration fixture: **passed in CI run `50826195543`**; this is not a replay of Main's missing historical migration lineage.
- Live Main remains untouched; no migration, merge, or deployment was performed.

## Zero-commission payment fixture and entitlement finding — 2026-12-21

- Added a separate third-seller test order to `supabase/tests/full_schema_payment_earning_runtime.sql` that calls the payment RPC with `p_commission_minor = p_amount_minor`, matching the live Main zero-commission guard. It asserts the seller payable receives the full captured amount, retained-liability account `2200` receives zero, the journal balances, and the order becomes paid. This fixture is isolated from the existing two-seller refund/payout debt test data.
- Historical Main baseline: the live `get_entitled_product_file(uuid)` predicate requires `payment_records.status = 'verified'`, so changing a payment to `partially_refunded` would deny all digital-file downloads for that order unless the forward migration updates both the metadata RPC and Storage helper. The active feature migration now updates both predicates to allow the partially-refunded payment while excluding only order items with a **settled** refund. This was verified by the disposable full-schema runtime test; the live Main function remains unchanged until a reviewed release.
- The frontend currently keeps digital file upload and download disabled (`DIGITAL_FILE_TRANSFER_ENABLED = false`). No live access behavior is being changed by this work.
- Product policy was subsequently confirmed by the user: request/approval does not revoke access; settlement revokes only the refunded order item; other products in the same order retain access. See the confirmation and runtime coverage below.

### Verification boundary

The Main catalog compatibility fixture, Seller NET payment runtime, product-level refund entitlement tests, payout lifecycle, and concurrent refund/payout tests all passed in CI run `50831739385` on commit `fcc9007b588c9aff38ee9893e2ef93d9da5b74e6`. Main database remains read-only; no production migration, merge, deploy, payment, or payout was performed.

## User policy confirmation and product-level entitlement runtime coverage — 2026-12-21

The user has explicitly confirmed the intended refund/download rule:

- Each refund request is for one specific order item.
- A request or approval alone does not revoke downloads.
- Only a settled refund revokes download access for that refunded order item.
- Other non-refunded products in the same order retain access after a partial refund.
- Separate products require separate refund requests; multiple partial requests for one item remain capped by that item's line total and the payment's remaining captured balance.

This supersedes the earlier “product policy unresolved” wording above.

### New runtime coverage committed

The final runtime test file, including repaired balanced SQL dollar delimiters, is present at commit `df26725f636308247b6e1bf5baaf855d003f4d97` in `supabase/tests/full_schema_refund_runtime.sql`:

1. Converts the two test products in the paid multi-item order to digital-file products and adds valid test file metadata.
2. Verifies both products remain downloadable after the first refund is requested and approved but before settlement.
3. After provider-confirmed settlement, verifies the refunded item is denied by both `get_entitled_product_file` and `can_read_digital_product_file`.
4. Verifies the non-refunded item in the same partially-refunded order remains downloadable through both metadata RPC and Storage helper.

This closes a test-coverage gap: prior release assertions checked function source text but the runtime suite did not exercise the product-level download outcome.

### Verification state

- The test file was read back from the feature branch after the commit; the new pre-settlement and retained-item assertions are present.
- PR #5 remains Open, Draft, and Unmerged at `df26725f636308247b6e1bf5baaf855d003f4d97`.
- GitHub Actions run `50826828520` on code commit `258ecdbda3c2053a6f4f3076cbcc299e48e558fc` completed with all five jobs successful: static checks, migration release gate, full-schema PostgreSQL release gate, payout maker-checker PostgreSQL test, and Staging payout maker-checker draft test.
- A fresh read-only Main migration ledger contains exactly 30 entries, latest `20261221080926_product_storage_mime_allowlist`.
- A fresh Main catalog read confirms all 14 public tables have RLS enabled. The live `get_entitled_product_file` still requires payment status `verified`; if the proposed refund migration were applied without the branch's revised entitlement function, partial refunds would deny all downloads in the order. The branch migration explicitly permits `partially_refunded` and excludes only settled refunded order items.
- No Main SQL/DDL, migration ledger, data, merge, deployment, or provider transfer was changed.

### Remaining release blocker

The exact first 16 Main historical migration SQL sources and the legacy game-wallet cleanup SQL remain unavailable. The connected tool surface exposes no backup/export retrieval operation. The disposable marketplace compatibility fixture passed CI, but it is not a full historical replay and does not remove the provenance blocker. It must remain clearly labelled as a catalog-derived compatibility fixture. The entitlement runtime test passed on a disposable database built from the branch's canonical migrations 001–011. It does not resolve the missing Main migration-lineage blocker or prove exact replay of Main's historical schema.


## Invalid admin refund decision guard — 2026-12-21

A focused review found a nullable-input edge case in `admin_review_order_refund`: SQL three-valued logic meant `p_decision NOT IN ('approve','reject')` did not reject NULL, and the function could fall through into the rejection branch when a valid rejection reason was supplied.

### Branch-only correction

- The guard now explicitly rejects `p_decision IS NULL` as well as values outside `approve/reject`.
- The full-schema runtime test now calls the admin RPC with a NULL decision and a valid-looking rejection reason, asserts the RPC returns `Unsupported refund decision`, and confirms the refund remains in `requested` status.
- The active payout review RPC was inspected in the same pass; its action guard already explicitly checks `p_action IS NULL`, so no payout change was needed.

### Verification

- Code commit: `258ecdbda3c2053a6f4f3076cbcc299e48e558fc`.
- GitHub Actions run `50826828520` completed all five jobs successfully, including SQL delimiter validation and full-schema PostgreSQL runtime. The runtime job passed the refund lifecycle, product-level download entitlement, partial-refund commission, refund settlement race, payout lifecycle, and payout race checks.
- The test ran only on the disposable PostgreSQL fixture created by CI. Main Supabase was not changed.
