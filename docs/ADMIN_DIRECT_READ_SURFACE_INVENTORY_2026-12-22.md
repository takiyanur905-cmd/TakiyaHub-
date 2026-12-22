# Admin direct-read and queue data exposure inventory — 2026-12-22

## Scope

Source review of current `main` migrations and `app.js`. This is not a live database test. Documentation only: no schema, grants, RLS, frontend, data, or hosted resource was changed.

This document complements the RPC inventory in PR #57. It focuses on direct PostgREST table/view reads performed by the browser, which bypass RPC-specific permission boundaries and are controlled by SQL grants plus RLS.

## Direct Admin reads found in the frontend

| Admin UI area | Direct query | Fields / volume | Current database boundary | Sensitivity / proposed capability |
|---|---|---|---|---|
| User management | `profiles` | id, display name, role, active status, created date; paged 50 | `profiles_select_self_or_admin` permits any active Admin to read all profiles | Account support; avoid exposing more profile columns than necessary |
| Seller application queue | `seller_applications` | legal name, shop name, description, contact phone, business identifier type/number | `seller_apps_select_owner_admin` permits any active Admin to read all applications | Seller onboarding; legal identifiers and phone are sensitive business data |
| Seller evidence | `seller_application_documents` | document type, object path, original name, MIME, byte size, timestamps; private Storage object access | owner or `is_admin()` read policy | Seller onboarding reviewer only; restrict document access and audit every access |
| Product moderation | `products` | pending product listing details | product read policy includes Admin | Catalog moderation; no finance/account access required |
| Payout queue | `seller_payout_requests` | seller id, amount, status, seller note, admin note, timestamps | `seller_payout_requests_owner_admin_read` permits any active Admin to read all requests | Finance-only; payout approval and settlement remain distinct actors |
| Refund queue (currently frontend-gated) | `refund_requests`, then `orders` | customer/order IDs, amount, reasons, review details | exact refund RLS must be checked in the refund migration before enabling | Finance/refund review; not currently operational in UI |
| Order operations | `orders` | order ID/number/status/amount/date; latest 50 | `orders_customer_read` permits customer owner or any Admin | Order operations; payment details should not be exposed unless required |
| Order event history | `order_status_events` | old/new status, note, actor time; latest 150 | inspect exact event-table policy before release; frontend assumes Admin can read | Order operations/audit; avoid unnecessary access to other domains |
| Ledger inspection (not currently queried by this Admin UI) | `ledger_accounts`, `ledger_transactions`, `ledger_entries` | account and transaction accounting records | each Admin-read policy uses `public.is_admin()`; authenticated has SELECT grants | Finance-only; broadest financial data exposure |

## SQL policy evidence in current main

The core migration explicitly defines these all-Admin reads:

- `profiles_select_self_or_admin`: profile owner or `public.is_admin()`.
- `seller_apps_select_owner_admin`: application owner or `public.is_admin()`.
- `orders_customer_read`: order customer or `public.is_admin()`.
- `order_items_customer_seller_admin_read`: customer, seller or `public.is_admin()`.
- `ledger_admin_read`, `ledger_tx_admin_read`, `ledger_entries_admin_read`: `public.is_admin()` for all three ledger tables.
- `seller_payout_requests_owner_admin_read`: seller owner or `public.is_admin()`.

The seller-application legal-document migration gives the owner or any `public.is_admin()` access to document metadata and private Storage objects. The account-lifecycle migration similarly uses `public.is_admin()` for lifecycle request reads and updates.

These policies are consistent with the current generic Admin role. They are not granular least-privilege controls.

## Important findings

### 1. One generic Admin currently crosses business domains

The same `is_admin()` predicate authorizes account/profile data, legal seller evidence, order queues, payout records and ledger data. A support operator who only needs account reactivation currently has the same read boundary as a finance operator. A catalog moderator also inherits broad profile/order/ledger reads.

### 2. Seller legal evidence deserves a narrower boundary

Seller evidence includes private credential files and business identifiers. Access should be limited to designated seller-onboarding reviewers, with a durable access audit. Merely hiding the seller queue in the browser is not sufficient.

### 3. Ledger reads should not be bundled with ordinary Admin access

The three ledger tables have explicit Admin-wide read policies. If the product adopts capabilities, these should be finance-only and preferably exposed through purpose-limited views/RPCs rather than broad raw-table reads.

### 4. Frontend query limits are not authorization

The `.limit(50)`, `.limit(100)`, and selected column lists in `app.js` are UI behavior only. A caller with the same database role can issue a different PostgREST query unless SQL grants and RLS prohibit it.

### 5. Refund reads remain gated

The current frontend hides refund queue loading behind `REFUND_REQUESTS_ENABLED`. Do not interpret the presence of the code as permission to activate refund access. Inspect the exact refund migration policies and preserve the existing fail-closed UI and provider-proof requirements.

## Draft capability-oriented read matrix

| Capability | Direct data access that may be needed | Explicitly excluded by default |
|---|---|---|
| `seller_application_review` | Pending seller applications and evidence metadata/private evidence | Ledger, payout, unrelated order/customer records |
| `catalog_moderation` | Pending product listings and required file metadata | Seller legal credentials, ledger, payout |
| `order_operations` | Operational order queue and status events | Raw ledger and payout settlement data |
| `account_support` | Minimal profile fields and lifecycle requests | Seller credential files, ledger, payout |
| `finance_refund_review` | Refund queue and limited order/payment facts | Seller legal documents, general profile browsing |
| `finance_payout_approval` | Payout requests and seller payable summary | Account deletion and catalog moderation |
| `finance_payout_settlement` | Approved payout plus minimal ledger/payment evidence | Same-request approval by the same actor |
| `finance_ledger_read` | Explicitly scoped ledger views | Broad access to private seller evidence and support data |

This is a draft matrix, not an approved policy or implementation. Exact role/capability names and membership rules remain product-owner decisions.

## Payout maker-checker source confirmation

The later current-main migration `20261220001000_seller_payout_maker_checker.sql` adds actor consistency constraints and records `approved_by` and `paid_by`. The final `admin_review_seller_payout` definition rejects settlement if the current actor is the approver and requires an externally completed transfer reference. This is a source-level control; it does not prove hosted deployment or real-world provider verification.

## Next safe implementation gate

1. Confirm the product-owner capability model before changing any RLS policy.
2. If approved, implement narrow SQL predicates or capability-check functions and purpose-limited views/RPCs; do not rely on frontend route visibility.
3. Add disposable-Postgres tests proving each capability can read only its assigned queue and cannot read other domains.
4. Add negative tests for direct PostgREST SELECT attempts, not just RPC calls.
5. Add audit events for viewing/downloading private seller evidence.
6. Keep payout approver/settler actor separation and all refund fail-closed conditions intact.
7. Validate exact hosted grants/RLS/JWT behavior only in isolated TakiyaHub staging, not Takiya Win or production.
