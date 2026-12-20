# TakiyaHub legacy migration crosswalk

**Status: REVIEW ONLY — no migration files were moved, renamed, deleted, or applied.**

This crosswalk is a repository source review, not proof of what is deployed in Supabase.
The live migration history and schema must be inspected before any cleanup or deployment.

## File-by-file inventory

| Legacy migration | Objects introduced or changed | Relationship to reviewed migration set | Risk if already applied |
|---|---|---|---|
| `202612200001_initial_marketplace.sql` | Creates `profiles`, `seller_applications`, `products`, `orders`, `order_items`, ledger tables and `audit_logs`; creates `protect_profile_privileges()` and `is_admin()`. | Names overlap with the new core migration, but the schemas are not equivalent. Legacy profiles use text `role` and `account_status`; newer code expects `account_role` and `is_active`. Legacy orders use subtotal/commission/seller_due and legacy status values; newer orders use total_minor and a different enum. | **Critical.** `CREATE TABLE IF NOT EXISTS` in the newer migration does not transform the legacy tables. New migrations and frontend RPCs may fail against the old shape. |
| `202612200002_admin_workflows.sql` | `admin_review_seller_application()`, `admin_review_product()`, `admin_set_user_status()`. | Similar business purpose to newer `review_seller_application()` and `review_product_listing()`, but names, table fields, status model and audit assumptions differ. | **High.** Old RPCs can remain callable and may expose an obsolete workflow unless privileges are checked. |
| `202612200003_security_hardening.sql` | Changes policies and grants for legacy seller applications, products, ledger, audit and profiles. | Security changes target legacy schema and old RPC names. They are not a substitute for reviewing the new security-hardening migration. | **High.** Policy/grant state may differ from what the new migrations assume. |
| `202612200004_order_refund_workflows.sql` | Creates `platform_settings`, `refund_requests`; creates `create_marketplace_order()`, `cancel_unpaid_order()`, `request_order_refund()`, `admin_review_refund_request()`. | The current reviewed design instead has `create_order()`, `cancel_unpaid_order()` and explicitly keeps refunds blocked pending an approved provider-confirmed refund/accounting policy. | **Critical.** Legacy refund RPCs may permit an unapproved refund process and must be reviewed for grants, policies, data and dependencies. |
| `202612200005_commission_admin_control.sql` | `admin_set_commission_bps()`. | The newer order/payment model records commission during verified payment posting; it does not yet establish a fully approved commercial commission policy. | **High.** Existing settings and RPC behavior may conflict with the later approved commission model. |
| `202612200006_refund_cumulative_limit.sql` | Replaces `request_order_refund()` with cumulative refund-limit logic. | Further modifies the legacy refund workflow; not part of the current provider-confirmed refund implementation. | **Critical.** Must inspect function body, grants and existing refund data before any retirement. |

## New reviewed migration generation

The ten reviewed migrations introduce a different schema generation:

1. `20261220000100_core_marketplace.sql` — typed enums, current profiles/products/orders/ledger model, signup and moderation RPCs.
2. `20261220000200_security_hardening.sql` — privileges and direct-write restrictions for current RPCs.
3. `20261220000300_orders_delivery_ledger.sql` — current order creation, payment records, private file delivery and service-role-only verified payment posting.
4. `20261220000400_admin_order_operations.sql` — order status audit events and admin lifecycle transitions.
5. `20261220000500_seller_order_view.sql` — seller-scoped order line visibility.
6. `20261220000600_admin_bootstrap_guard.sql` — trusted first-admin bootstrap compatibility.
7. `20261220000700_storage_object_approval_guard.sql` — verifies a real private Storage object before digital listing approval.
8. `20261220000800_seller_payable_summary.sql` — seller-scoped accrued payable summary.
9. `20261220000900_seller_payout_requests.sql` — payout request and accounting record after external transfer verification; does not send money.
10. `20261220001000_seller_payout_maker_checker.sql` — separate approval/payer attribution, rejection evidence, immutable payout lifecycle events, and fail-closed status constraints. Existing legacy approved/paid/rejected rows without truthful evidence cause validation to fail; they must be dispositioned before applying.

## Required reconciliation before changing files

1. Run `inspect_migration_history.sql` in the correct Supabase project and preserve the full output.
2. Run `inspect_live_schema.sql` separately and preserve its full output.
3. For each legacy migration version, compare the exact applied history record. Do not infer from the presence of tables alone.
4. If any legacy migration was applied, inventory its data, constraints, indexes, triggers, RLS policies, grants, RPC definitions and callers before drafting forward-only changes.
5. If none were applied, a separate reviewed change may move the six legacy files out of the active migration directory; do not silently delete them.
6. Apply the reviewed ten-file migration set only to a disposable staging project first. Run the SQL verification suite and role-based/browser tests there.
7. Keep production release blocked until staging evidence and owner sign-off exist.

## Explicit non-actions

- No Supabase project was accessed or changed during this repository audit.
- No SQL migration was applied.
- No legacy migration was removed, renamed or quarantined.
- No refund or real payment capability was activated.
- A passing GitHub static-check job does not prove PostgreSQL migrations or live application behavior.


## Additional reviewed dependency: seller payout ledger

The reviewed migration sequence intentionally adds `ledger_accounts.seller_id` and the unique seller-payable index in `20261220000300_orders_delivery_ledger.sql`, before `20261220000900_seller_payout_requests.sql` uses them. The core migration alone does not contain that column, but the complete nine-file sequence does. This is **not** a missing-column defect when migrations are applied in the documented order.

A follow-up hardening change makes both payout-request and payout-settlement account lookups require `account_type='liability'`, and the staging Release Gate now asserts the seller-specific account column/index and balanced-journal check. This remains unverified against a live Supabase database until the migrations and assertions run in staging.
