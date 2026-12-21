# TakiyaHub staging-to-main schema reconciliation plan

Date: 2026-12-21
Repository: takiyanur905-cmd/TakiyaHub- (main)

## Scope and safety

This is a read-only compatibility plan based on the current main-branch SQL migrations and a live schema inventory of the existing Supabase projects. It does not change either Supabase project. It does not select a production database, apply migrations, create a project, configure secrets, enable payouts, or move money.

## Current CI evidence

GitHub Actions run #445 (run ID 50662064990), commit 75e58ed7aa4276caa95cfd055274a5ad60989f27, completed with conclusion success. Its four jobs succeeded: static-checks, migration-release-gate, payout-maker-checker-postgres-test, and full-schema-postgres-release-gate.

This validates the reviewed repository migrations in disposable PostgreSQL and static source checks. It is not evidence that the live Staging schema is compatible or that browser/Auth/provider flows work.

## Live Staging inventory

Project: TakiyaHub-Staging (gfayftyjrbpxnajxtcve), ACTIVE_HEALTHY. Read-only public schema inventory returned 44 tables. Relevant current objects and columns:

- profiles: id, display_name, phone, created_at, updated_at
- user_roles: user_id, role, granted_by, granted_at
- seller_profiles: user_id, business_name, verification_status, verified_by, verified_at, created_at, updated_at
- orders: id, order_number, customer_id, seller_id, feature_key, status, currency, subtotal_paisa, commission_paisa, total_paisa, metadata, created_at, updated_at, checkout_key
- payments: id, order_id, provider, provider_reference, idempotency_key, amount_paisa, status, evidence_uri, reviewed_by, reviewed_at, created_at
- payouts: id, seller_id, idempotency_key, amount_paisa, method, destination_masked, status, proof_uri, requested_at, reviewed_by, reviewed_at, paid_at
- payout_reviews: id, payout_id, decision, reviewer_id, reason, proof_uri, created_at
- ledger_accounts: id, account_code, account_name, account_type, owner_user_id, currency, is_active, created_at
- digital_products: id, seller_id, title, description, price_paisa, file_object_path, version, status, created_at
- digital_product_deliveries: id, order_id, product_id, customer_id, seller_id, storage_object_path, product_version, download_limit, download_count, expires_at, created_at

## Contract mapping and blockers

| Current main app / migrations | Staging object | Assessment / required work |
|---|---|---|
| profiles.role enum + profiles.is_active | profiles + user_roles | Not equivalent by name or shape. Define an explicit, reviewed role mapping and active-account policy. Do not collapse multi-role rows into one role without a documented precedence rule. |
| seller_applications | seller_profiles | Different lifecycle and columns. Determine whether application history exists elsewhere; do not fabricate legal_name, contact_phone, review_note or application status. |
| products + product_files | digital_products | Not equivalent. Main supports listing fields, moderation state, delivery_type, separate file metadata; staging has a compact digital product/file path model. Preserve original records and add a versioned mapping only after checking every row and Storage object. |
| orders + order_items | orders with seller_id, feature_key, metadata | Different cardinality and checkout model. Main supports order items and multi-seller commission allocation. Do not infer order_items from metadata unless every payload is validated and a deterministic backfill is tested. |
| payment_records | payments | Different status/evidence and review semantics. Map only after verifying provider reference uniqueness, amount, currency, webhook/evidence trust, and refund lifecycle. |
| seller_payout_requests + seller_payout_events | payouts + payout_reviews | Not equivalent. Main requires explicit approve/reject actor evidence and a different Admin to record externally completed payment. Staging payout_reviews must be audited for actual actor separation and historical evidence before any migration. |
| ledger_accounts / ledger_transactions / ledger_entries | ledger_accounts / journal_entries / journal_lines | Different naming and column model. Verify account ownership, debit/credit sign convention, balanced journals, immutability, and all foreign keys before considering a mapping. |

### Amount-unit clarification

The earlier shorthand that described paisa vs minor as a unit mismatch needs precision: for BDT, one paisa is one hundredth of a taka, so a *_paisa integer and a *_minor integer can represent the same numeric unit if both schemas consistently use 1/100 BDT. The current evidence proves a column-name and contract difference, not a numerical scale difference. Before any conversion, inspect constraints, application code, sample values and provider amount conventions; never multiply or divide amounts merely to rename a column.

## Recommended forward-only work sequence

1. Freeze the current Staging schema as a reference; take and verify a provider-supported backup/export before any future write.
2. Inventory all 44 tables, columns, constraints, indexes, policies, grants, triggers, functions, enum values, and Storage bucket/object metadata. Include row counts and representative anonymized data-shape checks without exposing personal data.
3. Build a row-level mapping specification for profiles/roles, seller onboarding, products/files, orders/items, payment evidence, payout lifecycle, and ledger. Mark each source field as exact, transformable, unavailable, or requiring owner decision.
4. Resolve multi-role semantics, seller application history, multi-seller order decomposition, payment/refund evidence, payout maker-checker evidence, and ledger sign conventions before writing any migration.
5. Create forward-only compatibility migrations in a disposable clone, preserving source tables and adding reconciliation/audit tables. Avoid destructive renames, drops, guessed backfills, and silent status conversions.
6. Run full schema, RLS, SECURITY DEFINER, Auth, Storage, multi-seller order, refund, payout maker-checker, and concurrency tests against the clone. Compare row counts and financial control totals before/after.
7. Only after written owner sign-off, select the canonical project and plan a controlled deployment window. Keep payout settlement and digital file transfer disabled until their independent release gates pass.

## Project selection remains open

A fresh read-only inventory on 2026-12-21 shows that Primary TakiyaHub (botosranvfrifjfudbtc) is ACTIVE_HEALTHY and currently has 14 public tables: profiles, seller_applications, products, orders, order_items, ledger_accounts, ledger_transactions, ledger_entries, payment_records, product_files, order_status_events, seller_payout_requests, seller_payout_events, and seller_application_documents. This is a Marketplace-core schema shape, not the game/wallet schema previously described in an earlier draft of this document. The current live primary schema therefore aligns more closely with the main Marketplace migration contract than that earlier characterization suggested, but its 31 recorded migrations and live objects still require a complete contract check before it can be called canonical.

TakiyaHub-Staging (gfayftyjrbpxnajxtcve) is ACTIVE_HEALTHY and has 42 public tables in the latest read-only inventory (the earlier 44-table snapshot in this document is stale; counts can vary with schema changes and inventory timing). It remains a broader, separate Marketplace schema generation with different roles, seller, order, payment, payout, and journal contracts. Do not apply either schema generation over the other by assumption.

No project is selected as canonical by this document. The next safe technical step is a focused, read-only comparison of the live Primary TakiyaHub objects against every active main-branch migration, followed by a disposable PostgreSQL rehearsal for any missing forward-only changes. Do not apply migrations to either live project until that comparison and the owner release approval are complete.

## Primary live contract comparison — read-only follow-up (2026-12-21)

The Primary TakiyaHub public schema was compared against the current main-branch Marketplace migration contract and inspected through PostgreSQL catalogs. The live Primary contains all 14 expected Marketplace tables, the four expected public enums, the expected main order/payment/product/seller/payout table families, and the expected key constraints/indexes. Its payout maker-checker constraints include approval/rejection actor-time consistency and a distinct approver/payer check. Payout event rows are append-only by trigger. The live Primary RLS policy and table-grant inventory is consistent with the current closed-by-default finance-table intent: ledger tables expose authenticated SELECT only (RLS admin policy applies); payment records and payout requests/events have authenticated SELECT with admin/owner RLS; no direct anon grants were found in the inspected public table grants.

The Primary project has 31 recorded migrations. Its history includes an earlier game/wallet schema generation, explicit removal migrations for legacy game/demo wallet tables and RPC/auth triggers, the 10 Marketplace contract migrations, and subsequent Marketplace hardening/extension migrations (seller_application_legal_documents, seller_net_payable_accounting, and product_storage_mime_allowlist). This explains why migration history count is greater than the current Marketplace table count. The live table inventory is therefore substantially aligned with the current Marketplace contract; it is not evidence that Staging is aligned.

Important boundary: this was a catalog/metadata comparison, not a complete semantic equivalence proof. The live Primary has additive fields such as seller business-identifier fields and the seller application document table, and some live RPC signatures are extended beyond the first core migration. The current repo's active migration directory has 10 files; the Primary has 31 applied migration records, so the post-0010 hardening migrations must be located and compared to repository history before declaring reproducible-from-source parity. Still outstanding: exact defaults/nullability/column type comparison against all migration definitions, all policies and grants on every table, full SECURITY DEFINER body/ACL review, trigger/function source comparison, data-integrity assertions (orphan rows, balanced ledger totals, seller payable balances, payout actor evidence), Storage object/bucket policies, and frontend/Auth runtime checks.

Updated disposition: **Primary TakiyaHub is the leading candidate for canonical Marketplace database**, because its live schema is aligned with the main Marketplace table contract and Staging is a separate incompatible schema generation. This is a technical recommendation only, not a final canonical-project selection or authorization to change live settings/data. Keep Staging frozen as a reference. Do not apply migrations to either live project.

## Explicit non-actions

- No live SQL or migrations were executed.
- No live rows, policies, functions, Storage objects, or project settings were changed.
- No new Supabase project or paid service was created.
- No API keys, credentials, or user secrets were requested or stored.
- Payout settlement and digital file transfer remain fail-closed.

## 2026-12-21 follow-up security work

A Staging-specific payout maker-checker draft was added at `supabase/ops/drafts/staging_payout_maker_checker_2026-12-21.sql`, intentionally outside active migrations. It adds separate approver/payer/rejector attribution, append-only payout events, distinct-Admin settlement enforcement, and an idempotent balanced journal requirement. It aborts when legacy reviewed/finalized payouts exist, because actor history cannot be invented. The migration does not send money and is not approved for live application.

A disposable Staging-shaped fixture and runtime test were added, and a dedicated CI job was introduced. The runtime test covers Admin A approval, denial of Admin A self-settlement, Admin B settlement, duplicate settlement denial, journal idempotency, event capture and mandatory rejection reason. The test must pass before this draft can be called validated. See `docs/STAGING_SECURITY_PAYOUT_REVIEW_2026-12-21.md`.

Storage review found a private `digital-deliveries` bucket. Sellers can upload only under their own user-ID folder and read their own objects; no direct buyer read policy exists. Buyer delivery therefore needs a verified trusted service-role backend path and short-lived signed URLs. Keep delivery disabled; do not add a broad buyer read policy.

The Staging ledger currently exposes a global `cash_clearing` asset account, but no seller-specific liability account was observed. The draft blocks paid transition until the seller liability account exists and the balanced journal can be posted. No live changes were made.

A further finance-control review found the same-approver/same-completer gap in `admin_complete_refund`. The Staging draft now also records `completed_by` / `completed_at` and requires a different finance administrator for provider-confirmed refund completion. The disposable runtime test covers the refund maker-checker path as well as seller payout. This is not active or live-applied; its CI job must pass before it is considered validated.

The deployed `digital-product-download` Edge Function was also source-reviewed. It has JWT verification enabled, validates the user, scopes delivery lookup to the authenticated customer, creates a 60-second private-bucket signed URL, and calls an atomic download-finalization RPC before returning the URL. Its wildcard CORS origin should be narrowed to the chosen frontend domain. Runtime tests remain pending; do not enable digital delivery yet.

## Frontend activation blockers confirmed

The current main frontend source calls the main-schema payout RPC/table contract (`seller_payout_requests` / `admin_review_seller_payout`) and not the Staging `payouts` contract. `config.js` still has empty `supabaseUrl` and `supabaseAnonKey`. The frontend explicitly stops its real catalog when those values are absent. Therefore no honest browser/Auth smoke test can pass yet.

The current app keeps both `PAYOUT_SETTLEMENT_ENABLED = false` and `DIGITAL_FILE_TRANSFER_ENABLED = false`. Keep these disabled. Do not populate config with a guessed project or key: canonical project selection is still open and the existing projects have different schema generations. Only a public anon/publishable key may ever be used in browser config; never a service-role key.

## CI validation result for Staging remediation draft

GitHub Actions Run #484 (50663561033) passed all five jobs. The dedicated Staging-shaped PostgreSQL job applied the draft to a disposable database and passed two-admin payout and refund lifecycle checks plus a concurrent settlement race. This does not approve live application: legacy-row preflight, canonical project selection, provider integration, seller liability account provisioning, real Auth identities, and browser/Storage end-to-end verification remain outstanding.


## CI Run #490 result (2026-12-21)

GitHub Actions Run #490 (50664114164), commit 601ed6dc90889f04b24056bda954be3576a71319, completed successfully in all five jobs. The Staging-specific disposable PostgreSQL test passed two-admin payout/refund lifecycle checks and the concurrent settlement race (one payer, one journal, one paid transition). The full canonical migration schema and main payout maker-checker release gates also passed in disposable PostgreSQL. This is repository/fixture evidence only: it does not validate the live Staging schema, approve a live migration, or prove browser/Auth/provider integration. Live schema reconciliation and canonical project selection remain open.


## Primary SECURITY DEFINER review and financial integrity snapshot (2026-12-21)

Read-only review of the live Primary PostgreSQL catalog inspected all 18 public SECURITY DEFINER functions, their function-level settings, effective EXECUTE ACLs, and the source of the customer/seller/admin/payment/payout RPCs.

- All 18 functions use an explicitly fixed empty `search_path`.
- No function in this set grants EXECUTE to PUBLIC or anon. Fourteen intended user-facing RPCs are executable by authenticated; the payment-recording RPC is executable only by service_role; three trigger functions and the internal ledger-balance helper are not executable by authenticated. The Supabase Security Advisor reports 14 authenticated SECURITY DEFINER warnings because these application RPCs are callable by signed-in users. This is a review signal, not by itself proof of an authorization bypass.
- Reviewed caller gates: customer order creation checks authenticated identity, active customer role and published active-seller products; seller application, payout request, seller order/payable views, cancellation and digital-file entitlement paths bind actions/queries to auth.uid(); admin listing/application/order/payout review uses the active-admin predicate; verified payment recording requires a service_role JWT. Trigger-only functions are not client-callable.
- Payout maker-checker source requires a different active administrator for settlement, checks seller payable balance, writes a balanced payout journal, and records the transfer reference. Seller payout request creation locks the seller payable account while checking accrued balance minus outstanding requested/approved reservations.
- Multi-seller verified-payment allocation source uses proportional gross allocation, floors base shares, awards remaining minor units by largest remainder, and breaks ties by seller UUID. It asserts that allocated Seller NET equals the approved total and keeps the non-Seller-NET remainder in a liability account rather than Marketplace income.
- Aggregate read-only financial checks returned zero for: ledger transactions without entries; unbalanced ledger transactions; verified payment/order amount or currency mismatches; paid payout rows missing settlement evidence; and paid payouts where approver equals payer.

Supabase Security Advisor still reports 14 warning findings of type `authenticated_security_definer_function_executable`. Do not blanket-revoke these grants: authenticated access is required for the reviewed customer, seller and admin RPC workflows, and the inspected function bodies enforce their relevant identity/role checks. Keep the warning visible for ongoing review. Before release, still perform real two-account JWT/RPC authorization tests for each privileged path, review all RLS policies and Storage policies end-to-end, compare every live function body with a reproducible checked-in migration, and validate the frontend/Auth/provider flows. The current active migration directory has 10 files while Primary records 31 applied migrations; source reproducibility of later hardening remains a blocker.

This was strictly read-only against Primary. No SQL, ACL, function, policy, row, Storage object, project setting, or payout state was changed. The documentation update records findings only; it does not select a canonical project or authorize deployment.


## PR #4 source-parity and two-identity fixture follow-up (2026-12-21)

A fresh read-only comparison of Primary's 31 applied migration records with GitHub branches found that the open PR #4 (`fix/seller-payable-net-earnings`, head `83b1ddbaf029a69052a534a2d51f26b962b6901a`) contains a reviewed 16-file Marketplace migration allowlist. It carries the four post-0010 Marketplace migrations already present in Primary's history (`profiles_self_update_column_grants`, `seller_application_legal_documents`, `seller_net_payable_accounting`, `product_storage_mime_allowlist`) plus two forward-only guards not yet applied to Primary (`seller_application_live_object_guard`, `product_listing_live_object_guard`). The PR's migration inventory CI reports that the sixteen-file allowlist matches. The PR remains OPEN and UNMERGED; main still has only the original 10 active Marketplace migrations. Do not merge or deploy without the separate owner approval. The older game/wallet migration history and legacy-removal records are historical project lineage, not a reason to reintroduce obsolete game tables into a clean Marketplace install; retain a clear documented migration baseline for fresh environments.

The same PR adds a SECURITY DEFINER ACL regression test covering all public definer functions, with exact authenticated RPC allowlist, service-role-only backend RPCs, no anon/PUBLIC execute, and fixed empty search_path. It also adds a disposable PostgreSQL adversarial JWT/RLS/RPC runtime test using two synthetic customers, two sellers and two Admin identities. Covered denials include cross-customer reads, customer self-role elevation, customer invoking Admin/payout RPCs, seller invoking Admin/customer RPCs, inactive seller actions, and stale Admin JWT after authoritative role revocation. The PR's seven-job quality run (GitHub Actions run 50794341349) completed successfully, including migration-release-gate, full-schema-postgres-release-gate, seller-net-payable-postgres-test, payout-maker-checker-postgres-test, static-checks and browser-smoke. The separate combined refund/delivery run 50794341279 also succeeded.

Important qualification: these are synthetic JWT identities in disposable PostgreSQL, not real Supabase Auth users. The browser smoke log explicitly says Supabase Auth is mocked; it covers desktop/mobile signup, login session, logout, password reset and recovery UI behavior, but is not a live email/Auth/provider test. Primary currently has zero Auth users (per the PR's read-only live inventory), so real two-account JWT/RPC tests cannot be executed against existing live identities. Do not create test accounts, send emails, configure providers, or change live Auth settings without owner authorization and any required cost disclosure.

Current main branch's latest quality run 50797585308 also completed successfully for the documentation-only commit. This does not include the PR #4 migration additions or its expanded runtime tests because PR #4 is still unmerged.

Disposition: the source-parity work and synthetic two-identity regression coverage are prepared and green on PR #4, but not yet part of main. Live Primary remains unchanged. Before claiming this task fully released, require owner approval to merge PR #4, then separately approve any live-only forward migration (the two live Storage-object guards), and later arrange authorized real Auth accounts plus live email/Storage/API testing. No merge, deployment, live SQL, Auth account creation, email send, or provider configuration was performed.
