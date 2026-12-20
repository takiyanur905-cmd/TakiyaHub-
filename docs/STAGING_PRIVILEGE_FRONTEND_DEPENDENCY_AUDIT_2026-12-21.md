# Staging privilege and frontend dependency audit — 2026-12-21

## Scope

Read-only reinspection of live Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`) and GitHub `main/app.js`. No database writes, grants, policies, Storage settings, or application code were changed.

## Confirmed privilege snapshot

For 44 public tables, `has_table_privilege` reported:
- `anon`: SELECT 39, INSERT 39, UPDATE 39, DELETE 39.
- `authenticated`: SELECT 40, INSERT 39, UPDATE 39, DELETE 39.
- `service_role`: all four privileges on 44.

The privilege check is effective privilege (including inherited/PUBLIC grants); it is not proof that rows are exposed. RLS is enabled on all 44 inspected tables.

Policy inventory:
- 39 authenticated SELECT policies plus one SELECT policy shared by anon/authenticated;
- 18 authenticated INSERT policies;
- 19 authenticated UPDATE policies;
- no public-schema DELETE policies in the inspected inventory.

The current role/table matrix has high-risk direct API privilege combinations on finance and identity tables. Examples confirmed:
- anon and authenticated have SELECT/INSERT/UPDATE/DELETE privileges on `orders`, `payments`, `commissions`, `commission_adjustments`, `refunds`, `refund_reviews`, `payouts`, `payout_reviews`, `profiles`, and `seller_profiles`;
- anon/authenticated do not have table privileges on `journal_entries`, `journal_lines`, `ledger_accounts`, or `user_roles`;
- `digital_product_deliveries`: authenticated SELECT only; anon has no table privilege.

This is a least-privilege concern, not proof of row exposure: all inspected tables have RLS enabled and policies currently restrict rows. Still, the API grant surface is broader than necessary and needs explicit role-by-table narrowing.

## Frontend dependency findings

The current GitHub main `app.js` is not schema-compatible with this Staging generation. It directly expects:
- `profiles.display_name, role, is_active`, while Staging `profiles` currently has `display_name, phone` and roles are stored in `user_roles`;
- `seller_applications`, `products`, `product_files`, `order_items`, `seller_payout_requests`, `order_status_events`, which are not the matching Staging table generation (Staging uses `seller_profiles`, `digital_products`, `digital_product_deliveries`, `payouts`, and a different orders model);
- RPCs such as `get_seller_payable_summary`, `request_seller_payout`, `admin_review_seller_payout`, `create_order`, `cancel_unpaid_order`, and `admin_advance_order`, whose signatures and semantics must not be assumed to match Staging RPCs.

Therefore, do not apply a blanket privilege migration based on main-branch frontend call-sites. First choose and reconcile one canonical schema generation. A direct deployment of this main frontend against the current Staging schema would fail on several expected tables/columns/RPCs.

## Finance RPC execute snapshot

The following inspected SECURITY DEFINER RPCs are executable by authenticated and not anon:
- `admin_complete_refund(uuid,text,text,text)`
- `admin_review_payment(uuid,text,text)`
- `admin_review_payout(uuid,text,text,text)`
- `admin_review_refund(uuid,text,text)`
- `request_refund(uuid,bigint,text,text)`
- `request_seller_payout(bigint,text,text,text)`

This is consistent with authenticated application RPC endpoints only if each function enforces role, ownership, active-account, state-transition, and idempotency checks internally. This inventory is not a substitute for JWT runtime tests.

## Release blockers / next actions

1. Confirm canonical schema generation before attempting frontend or privilege migration.
2. Produce a table-by-table desired privilege matrix from the canonical app and its exact RPC call-sites.
3. Keep finance/audit/ledger tables RPC-mediated; no direct browser INSERT/UPDATE/DELETE.
4. Remove anon write privileges from all tables unless a specific documented public write endpoint requires them; prefer narrow RPCs for public submissions.
5. For authenticated direct table reads/writes, retain only operations actually used by the canonical frontend and protected by ownership/role RLS policies.
6. Test customer A/B, seller A/B, inactive account, finance admin A/B, super admin, anon, and service_role with real JWT contexts.
7. Recheck RLS policies and SECURITY DEFINER function grants independently after any proposed change.

## Decision

No live grant migration should be applied yet. The mismatch between main frontend and Staging schema is a higher-order blocker: changing grants before selecting the canonical schema could lock out required app paths or preserve privileges for the wrong app generation. Payout and digital delivery remain feature-off.
