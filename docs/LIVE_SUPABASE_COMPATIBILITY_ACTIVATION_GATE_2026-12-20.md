# Live Supabase compatibility and activation gate — 2026-12-20

## Verified current CI

GitHub Actions run 50661336353 (run #440), commit 8051a45c5a325f8e59e60cd8025bb5d9c4f02912, completed successfully in all four jobs:
- static-checks: success
- migration-release-gate: success
- full-schema-postgres-release-gate: success
- payout-maker-checker-postgres-test: success

The full-schema job bootstrapped disposable Auth/Storage catalog stubs, applied migrations 001–010 in order, ran the read-only legacy payout preflight, applied the maker-checker migration, and passed full database Release Gate assertions, payout lifecycle/RLS checks, and concurrent settlement race checks. The maker-checker job also passed its two-admin lifecycle/RLS and concurrent settlement tests. Static checks include the auth lifecycle source contract, but explicitly do not prove real email delivery, sessions, recovery, or browser behavior. This is CI/disposable PostgreSQL evidence only, not a live Supabase or browser test.

## Latest CI verification

GitHub Actions run 50661939133 (run #444, commit 95c34625190cc346e66d5e5a312a94138260c4bc) completed successfully in all four jobs: full-schema-postgres-release-gate, payout-maker-checker-postgres-test, static-checks, and migration-release-gate. This confirms the documentation-only commit did not break CI; it remains disposable CI evidence, not live Supabase/browser validation.

GitHub Actions run 50661679680 (run #442) completed successfully in all four jobs: static-checks, migration-release-gate, full-schema-postgres-release-gate, and payout-maker-checker-postgres-test. The full-schema job applied migrations 001–010 to a disposable PostgreSQL database, then passed release assertions, payout lifecycle/RLS checks, and a concurrent settlement race. The maker-checker job passed its two-admin lifecycle/RLS and concurrent settlement tests. This remains disposable CI evidence only; it does not validate either live Supabase project or real browser sessions.

## Read-only live project inventory

A read-only Supabase inventory on 2026-12-20 returned:
- Primary project `botosranvfrifjfudbtc`, TakiyaHub, ACTIVE_HEALTHY, region eu-west-1. It contains the game/wallet/referral schema (profiles, game_scores, demo_wallets, demo_coin_transactions, wallet_balances, wallet_transactions, referral tables). Its migration history contains 15 game/platform migrations. It does not expose the marketplace table contract expected by the current main frontend.
- Staging project `gfayftyjrbpxnajxtcve`, TakiyaHub-Staging, ACTIVE_HEALTHY, region eu-west-1. It contains a marketplace schema generation with roles, orders, payouts, digital_products/digital_product_deliveries, and related accounting tables. Its migration history contains a separate 39-migration schema generation. Its names and data contracts differ from the main frontend/current main migrations, including `payouts` rather than `seller_payout_requests`, `digital_products` rather than `products`, and paisa-based accounting rather than the main branch's minor-unit contract.
- A subsequent read-only `list_projects` inventory returned only the two active projects above; `takiya-win` was not returned. This does not by itself prove permanent deletion, so its deletion status remains unverified.

No SQL was executed against either live project. No migrations were applied. No data was changed. The latest project inventory still shows exactly two active projects: TakiyaHub and TakiyaHub-Staging.

## Exact live schema contract differences (read-only table inspection)

A follow-up read-only table/column inspection confirmed the incompatibility is structural, not only a naming preference:

| Contract | Current main migrations/frontend | Primary TakiyaHub | TakiyaHub-Staging |
|---|---|---|---|
| Profile role | `profiles.role` enum + `is_active` | `profiles.username`; no role or active column | role is in separate `user_roles`; `profiles` has display_name/phone, no role or active column |
| Product table | `products` | Not present in inspected game schema | `digital_products` |
| Order amount | `subtotal_minor`, `commission_minor`, `total_minor` | No marketplace orders contract | `subtotal_paisa`, `commission_paisa`, `total_paisa` |
| Payout request | `seller_payout_requests` with maker-checker migration 010 | Not present | `payouts` plus separate `payout_reviews` |
| Seller payable model | Main-schema liability ledger and seller payout requests | Demo/reward wallets and wallet transactions | Separate accounting ledger and payout workflow |
| Migration history | Repository's reviewed 001–010 sequence | 15 game/platform migrations | 39 staging marketplace migrations |

The primary project has a game-focused profile shape and no inspected Marketplace product/order tables. Staging has a more extensive Marketplace feature schema, but its profile-role model, product/order/payment/payout structures and accounting units do not match the current main frontend. Therefore neither database is a drop-in target for the current `app.js`.

This inspection was read-only. Row counts returned zero for the inspected primary game tables and staging core account/order tables; this is not a complete data backup or proof that every table is empty. Do not infer that the projects are safe to reset.

## Compatibility decision

**Do not apply main-branch migrations 001–010 to either existing project.**
- Applying the marketplace migration sequence to Primary would be an unsafe schema-generation collision with the game/wallet project.
- Applying it to Staging without a formal reconciliation would create a third overlapping contract, because Staging is already on a different marketplace generation.
- The frontend's public `config.js` currently has empty Supabase URL and publishable key, so the deployed browser app is not connected to a canonical compatible database.

The next engineering step is not a blind migration. It is a deliberate schema reconciliation: choose a canonical schema generation, map every frontend table/RPC/enum/Storage contract, prepare forward-only migrations and data-preservation plan, and test the result in an isolated environment before production.

## Remaining owner/provider-dependent gates

1. Confirm which project is intended to be canonical for the current TakiyaHub marketplace. Do not assume the Primary game project or Staging marketplace generation is the intended target.
2. Provide/configure a canonical test project's public URL and publishable key in the deployment environment. Never use a service-role/secret key in browser configuration.
3. Browser tests require two controlled Admin accounts and separate customer/seller test accounts. No passwords, OTPs, tokens, or private keys should be sent in chat.
4. Provider eligibility cannot be approved by source code. The business owner must obtain written confirmation and complete KYC/onboarding. No provider credentials or payout account are configured.
5. Keep payout settlement disabled until a selected provider's server-side integration, signed webhook verification, idempotency/reconciliation, two-person authorization, and sandbox tests pass.

## No activation

No live migrations, browser tests, payment-provider onboarding, paid services, or money movement were performed. The payout UI remains fail-closed. Overall activation is not approved.

## Frontend-to-database contract inventory (source audit)

A source-level audit of the current `app.js` (main branch) identified the following direct dependencies. This is a code inventory, not proof that the live projects expose compatible objects.

### Tables and columns read/written by the browser

- `profiles`: `id, display_name, role, is_active`.
- `seller_applications`: `id, user_id, shop_name, legal_name, description, contact_phone, status, review_note, created_at`.
- `products`: `id, seller_id, title, slug, summary, description, category, price_minor, currency, delivery_type, status, rejection_note, published_at, created_at`.
- `product_files`: `product_id, object_path, original_name, mime_type, byte_size, uploaded_by`.
- `orders`: `id, order_number, customer_id, status, total_minor, created_at`.
- `order_items`: `order_id, product_id, product_title_snapshot`.
- `seller_payout_requests`: `id, seller_id, amount_minor, status, seller_note, admin_note, transfer_reference, reviewed_at, paid_at, created_at`.
- `order_status_events`: `order_id, old_status, new_status, note, changed_at`.
- Ledger objects used by the payout settlement function: `ledger_accounts`, `ledger_entries`, and `ledger_transactions`.

### RPCs called by the browser

- Seller/customer: `apply_as_seller`, `create_order`, `get_seller_order_items`, `get_seller_payable_summary`, `request_seller_payout`, `cancel_seller_payout_request`, `cancel_unpaid_order`.
- Admin: `review_seller_application`, `review_product_listing`, `admin_advance_order`, `admin_review_seller_payout`.
- Digital delivery (currently disabled in the UI): `get_entitled_product_file`.

### Auth and Storage dependencies

- Supabase Auth: `getSession`, `onAuthStateChange`, `signUp`, `signInWithPassword`, `resetPasswordForEmail`, `updateUser`, and `signOut`.
- Private Storage bucket: `takiya-product-files`; browser upload/download paths are currently blocked by fail-closed feature flags pending server-side validation and entitlement tests.
- Browser configuration `config.js` currently contains empty `supabaseUrl` and `supabaseAnonKey`. Only a public anon/publishable key may be placed in browser configuration; never a service-role key.

### Activation implication

A valid compatibility sign-off must check every table, column, RPC signature/return shape, enum/status value, RLS policy, Auth redirect/email setting, and Storage bucket/policy above against the selected canonical project. Checking table names alone is insufficient. The live Staging project’s `digital_products` / `payouts` generation does not satisfy the current browser’s `products` / `seller_payout_requests` contract by name, and the profile-role and amount-unit differences remain blockers. Do not enable the UI flags or populate production browser configuration until this full contract is reconciled and tested in an isolated database.


## 2026-12-21 reconciliation update

GitHub Actions run #445 (run ID 50662064990), commit 75e58ed7aa4276caa95cfd055274a5ad60989f27, completed successfully in all four jobs, including full-schema disposable PostgreSQL Release Gate and two-admin payout maker-checker/concurrency tests. This is not live Supabase or browser validation.

A fresh read-only Staging inventory returned 44 public tables. The relevant exact table/column mapping and safe forward-only work sequence are documented in `docs/STAGING_TO_MAIN_SCHEMA_RECONCILIATION_PLAN_2026-12-21.md`.

Amount-unit precision: `paisa` and generic `minor` can both mean 1/100 BDT. The observed difference is currently proven to be a column/contract naming difference, not proof of a numerical scale mismatch. Do not convert amounts until application conventions, constraints, sample values, and provider conventions are checked.

No live database changes were made. No project was selected as canonical. Payout settlement and digital file transfer remain disabled.


## 2026-12-21 Staging security review update

GitHub Actions CI run #446 (50662334237), commit 3efcbdf0daced85f47117b02090ab939170185b0, completed successfully in all four jobs. This is disposable PostgreSQL CI evidence, not live Staging validation.

Read-only inspection of Staging policies, triggers, SECURITY DEFINER definitions and ACLs found a critical payout blocker: `admin_review_payout` checks finance-admin status and blocks seller self-review, but does not enforce that the finance administrator marking a payout paid is different from the administrator who approved it. The inspected `payouts` table has `reviewed_by`, but no distinct `approved_by` and `paid_by` actor fields. Real payout settlement must remain disabled until database-enforced maker-checker evidence and two-admin negative/positive/concurrency tests are implemented.

Full findings and remediation requirements: `docs/STAGING_SECURITY_PAYOUT_REVIEW_2026-12-21.md`. No live data or database objects were changed.

## 2026-12-21 Staging finance hardening CI result

GitHub Actions Run #484 (50663561033) passed all five jobs. The Staging-specific payout/refund draft passed disposable PostgreSQL tests for separate approval and completion actors, append-only payout events, required balanced/idempotent payout journal, duplicate settlement denial, and a concurrent two-finance-admin settlement race. This does not authorize live application: no live Staging changes were made, and the draft's legacy-row preflight, seller liability account mapping, canonical project selection, provider integration, Auth identities and browser/Storage tests remain required.
