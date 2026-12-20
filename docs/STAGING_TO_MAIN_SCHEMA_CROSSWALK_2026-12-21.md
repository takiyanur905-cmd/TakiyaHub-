# TakiyaHub Staging-to-Main Schema Crosswalk (2026-12-21)

## Scope and safety

This is a read-only reconciliation note. It compares the GitHub `main` migration contract (migrations `20261220000100` through `20261220001000`) with the live Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`). No SQL writes, migration application, data updates, grants, or project operations were performed.

The GitHub main migrations are the proposed application contract, not proof that either live database is compatible. The staging project must not be treated as production-ready merely because its tables have similar names.

## Executive finding

**The live Staging schema is a separate Marketplace schema generation, not a deployable instance of the current GitHub main contract.** It has several important entities that overlap by business meaning, but the table names, columns, status models, money-unit suffixes, relationships, and accounting journal structure differ. Directly applying the main migrations over Staging is unsafe.

The Staging catalog currently contains no `seller_applications`, `products`, `product_files`, `order_items`, `seller_payout_requests`, `ledger_transactions`, or `ledger_entries` tables. Instead, it contains `seller_profiles`, `digital_products`, `digital_product_deliveries`, `payouts`, `journal_entries`, and `journal_lines`.

## Table-by-table crosswalk

| GitHub main contract | Live Staging counterpart | Compatibility | Notes / required treatment |
|---|---|---|---|
| `profiles(id, display_name, phone, role, is_active, ...)` | `profiles(id, display_name, phone, created_at, updated_at)` + `user_roles(user_id, role, granted_by, granted_at)` | **Not compatible** | Staging has no `profiles.role` or `profiles.is_active`; roles are a separate multi-row relation with additional role values. Requires an explicit role precedence and account-active model; do not merge by column-name guess. |
| `seller_applications` | `seller_profiles` | **Different lifecycle** | Staging seller profile stores business name and verification status; it is not the same as the main application record with legal name, shop name, description, contact phone, reviewer, review note, and review timestamp. Historical application details cannot be reconstructed from seller_profiles. |
| `products` | `digital_products` (plus other Staging product-domain tables) | **Not compatible** | Main supports digital-file and service delivery, slug, summary, category, `price_minor`, currency, listing status and publication metadata. Staging digital_products has `price_paisa`, `file_object_path`, version and its own status. It cannot represent the complete main product contract without a designed mapping. |
| `product_files` + private bucket `takiya-product-files` | `digital_products.file_object_path` + `digital-deliveries` bucket / delivery records | **Not compatible** | Main uses a separate product-file metadata table and a specific private bucket. Staging embeds an object path on digital_products and uses a different delivery implementation/bucket. Do not copy object paths or change bucket policy without an object inventory and ownership check. |
| `orders` with `customer_id,status,currency,subtotal_minor,commission_minor,total_minor` | `orders` with `customer_id,seller_id,feature_key,status,currency,subtotal_paisa,commission_paisa,total_paisa,metadata,checkout_key` | **Not compatible** | Staging is single-seller-shaped at the order header and includes feature/metadata fields; main order header is multi-seller-neutral and uses order_items. Status values differ. |
| `order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor)` | **No table found** | **Missing** | Staging order metadata is not a substitute for normalized line items. Do not infer seller allocations, item quantities, or snapshots from arbitrary JSON metadata. |
| `payment_records(order_id,provider,provider_reference,amount_minor,currency,status)` | `payments(order_id,provider,provider_reference,idempotency_key,amount_paisa,status,evidence_uri,reviewed_by,reviewed_at)` | **Different payment model** | Staging has manual-review/evidence fields and a separate payment_reviews table; main records trusted verified payment facts and its own idempotency/provider uniqueness rules. Provider verification and payment state transitions need explicit mapping. |
| Main commission/payment earning recognition and seller-specific liability accounts | `commissions` plus `ledger_accounts(owner_user_id,account_code,account_type,...)`, `journal_entries`, `journal_lines` | **Not compatible** | Both have commissions and double-entry journal concepts, but account identifiers, column names, entry relationships, and amount suffixes differ. Live Staging currently has no seller-specific payable account confirmed in its account catalog. Existing `admin_review_payment` does not post seller payable. |
| `ledger_accounts(code,name,account_type,currency,seller_id)` | `ledger_accounts(account_code,account_name,account_type,owner_user_id,currency,is_active)` | **Partial semantic overlap** | A seller owner field exists, but the main schema's exact account code/type semantics differ. The current Staging account catalog does not establish a seller liability account per seller. |
| `ledger_transactions` + `ledger_entries(transaction_id,account_id,debit_minor,credit_minor)` | `journal_entries` + `journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)` | **Different journal contract** | Similar accounting purpose, different table/column names, foreign keys and units. A tested forward-only migration would need a complete journal-balance and idempotency crosswalk. |
| `seller_payout_requests` | `payouts` + `payout_reviews` | **Not compatible** | Main has request, seller/admin notes, transfer reference, reviewed actor/time, and maker-checker extension. Staging has method, masked destination, proof URI and payout_reviews. Live Staging permits the same finance admin to approve and mark paid; keep payouts disabled until distinct-actor controls are live and verified. |
| No canonical main refund workflow yet | `refunds` + `refund_reviews` + commission adjustment tables | **Policy and control gap** | Staging has a refund flow, but completion does not currently require a different finance admin from the approver. Main does not yet define a canonical refund policy/workflow. Refund commission reversal and already-paid seller clawback rules must be approved before implementation. |
| `order_status_events` | No exact same-name table confirmed | **Missing / different** | Staging order lifecycle and audit data need a dedicated event-history mapping; do not silently drop status history. |
| `digital_product_deliveries` | `digital_product_deliveries` | **Partial overlap only** | Staging delivery records reference `digital_products`, use Staging-specific columns and signed-download function. Main uses `products` / `product_files` and a different Storage bucket. Keep digital transfer disabled pending runtime tests and bucket/CORS review. |

## Monetary units

- GitHub main contract uses `*_minor` for BDT values.
- Live Staging uses `*_paisa`.
- Both naming conventions may represent hundredths of a taka, but the migration must not assume this for historical data until every table, provider amount, rounding rule, and journal is reconciled. Confirm with representative read-only aggregates and documented product rules before conversion.
- Never divide or multiply values simply because the suffix differs.

## Security and release blockers confirmed on live Staging

1. All inspected public tables have RLS enabled. Four finance tables (`journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`) have no direct client table privileges in the inspected grants; preserve this closed-by-default posture.
2. The inspected SECURITY DEFINER functions have explicit fixed `search_path` settings. The security linter separately reports 32 SECURITY DEFINER functions executable by `authenticated`; these require per-function authorization/negative-path review, not a blanket revoke.
3. No inspected SECURITY DEFINER function was executable by `anon`.
4. Live Staging payout review currently allows one finance admin to approve and mark paid. Live refund completion does not require the completion actor to differ from the approver.
5. The digital download Edge Function is active with JWT verification, but runtime abuse cases, wildcard CORS restriction, bucket MIME constraints, and full customer/expiry/download-limit tests remain outstanding.
6. The currently inspected Staging tables reported zero rows for the Marketplace finance/order entities; this is only a point-in-time catalog count, not a guarantee that no data exists in other schemas, Storage, Auth, logs, or connected systems.

## Safe migration strategy

1. Freeze the canonical target contract to the GitHub main migrations only after product-owner review.
2. Build a disposable database from the exact main migrations and run all CI release gates there.
3. Produce a row-level source inventory for Staging: table counts, key distributions, orphan checks, storage object inventory, Auth user linkage, and ledger balance totals. Do not export secrets or personal data into GitHub.
4. Approve explicit transformations for profiles/roles, seller applications, products/files, orders/order items, payment records, commissions, journal accounts/entries, payouts and refund history.
5. Add idempotent, forward-only migration scripts with preflight assertions and post-migration reconciliation totals. Preserve original IDs and source provenance where possible.
6. Run the conversion against a disposable copy first; compare counts, sums, foreign keys, journal balances, seller payable totals and payout/refund actor history.
7. Only after written approval, backup and rollback planning, and a successful release gate should any live database migration be considered.

## Explicitly not done

- No live SQL DDL/DML, grants, RLS policy changes, or Edge Function changes.
- No live payout, refund, payment, or digital delivery enabled.
- No Supabase project created, deleted, paused, or upgraded.
- No paid provider or service selected or purchased.

## Evidence sources

- GitHub main migration set: `supabase/migrations/20261220000100_core_marketplace.sql` through `20261220001000_seller_payout_maker_checker.sql`.
- Live Staging catalog read: project `gfayftyjrbpxnajxtcve`, public schema table/column inventory and RLS metadata, checked 2026-12-21.
- Prior read-only Staging RPC/security review: `docs/STAGING_SECURITY_REVIEW_2026-12-21.md`.
