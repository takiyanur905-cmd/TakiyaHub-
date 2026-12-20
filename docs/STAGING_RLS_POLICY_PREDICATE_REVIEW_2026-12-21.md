# TakiyaHub Staging RLS Policy Predicate Review (2026-12-21)

## Scope
Read-only inspection of live Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`) and GitHub `main` migrations. No database writes, grants, RLS edits, migrations, project operations, payments, refunds, or payouts were performed.

## Live Staging policy predicate findings

The following exact policy predicates were read from `pg_policy`:

| Table | Policy | Command | Predicate / restriction |
|---|---|---:|---|
| profiles | profiles_select_self | SELECT | `id = auth.uid()` |
| profiles | profiles_update_self | UPDATE | USING and WITH CHECK both require `id = auth.uid()` |
| seller_profiles | seller_profile_read_self | SELECT | own `user_id`, or super_admin/seller_admin/support_admin |
| orders | orders_read_participant | SELECT | customer, seller, or super_admin/finance_admin/seller_admin/support_admin/analyst |
| payments | payments_read_customer | SELECT | related order customer, super_admin, or finance_admin |
| commissions | commissions_read_seller | SELECT | own seller row, or super_admin/finance_admin/analyst |
| commission_adjustments | commission_adjustments_finance_read | SELECT | `is_finance_admin()` |
| refunds | refunds_read_requester | SELECT | requester, super_admin, finance_admin, or support_admin |
| refund_reviews | refund_reviews_finance_read | SELECT | `is_finance_admin()` |
| payouts | payouts_read_seller | SELECT | own seller row, super_admin, or finance_admin |
| payout_reviews | payout_reviews_finance_read | SELECT | `is_finance_admin()` |
| digital_products | digital_products_owner_or_admin_read | SELECT | own seller row, or super_admin/content_admin/seller_admin |
| digital_products | digital_products_owner_insert | INSERT | seller_id must equal auth.uid() and caller must be approved seller |
| digital_products | digital_products_owner_update | UPDATE | USING and WITH CHECK require own seller_id and approved seller |
| digital_product_deliveries | digital_delivery_participant_read | SELECT | customer or seller participant |

The reviewed finance journal tables and `user_roles` have no direct browser table privileges in the previously captured effective privilege inventory. This closed-by-default posture should be preserved.

## Interpretation: privileges are not the same as row access

The previous catalog inventory showed broad effective table grants for anon/authenticated on many public tables, while all 44 inspected tables had RLS enabled. This policy-predicate review shows that many sensitive policies are explicitly for `authenticated`, and their predicates narrow rows to owners, participants, or specific roles. Therefore, the grant counts alone do not prove that anon can read or mutate protected rows.

However, the broad grants remain unnecessary attack surface and should be reduced only after the canonical frontend/RPC contract is fixed and a full dependency-aware grant plan is tested. Do not blanket-revoke grants against the live project: the current GitHub frontend and live Staging schema are different generations.

## Main migration contract: additional authorization concern

GitHub main migration 001 defines `account_role` as only `customer`, `seller`, and `admin`. Migration 002's `is_admin()` is the shared authorization gate used by admin RPCs. Migration 010 adds distinct-actor approval/settlement checks for payouts, but still relies on this generic admin role gate.

This means the main migration set does not yet express separate least-privilege finance, content, support, and seller-admin roles that already exist in Staging's `user_roles`. The main schema is a cleaner candidate for the current frontend contract, but it is not ready to be declared canonical for production until the intended admin role model is explicitly reconciled and tested. In particular, generic `admin` must not silently be treated as equivalent to finance-admin for every payment/refund/payout action.

## Key release blockers reaffirmed

1. Live Staging is not schema-compatible with GitHub main; direct migration application remains unsafe.
2. Staging has RLS on all 44 inspected public tables, but broad table grants remain a least-privilege hardening item.
3. Finance RPCs still need JWT runtime tests for anonymous denial, customer/seller denial, active account checks, role checks, actor separation, state transitions, idempotency, and concurrency.
4. Main's generic `admin` role does not yet encode finance-specific authorization.
5. Staging's live payout/refund actor-separation gaps remain; disposable tests passing do not mean the live functions are fixed.
6. Digital delivery remains disabled pending runtime tests, CORS restriction, MIME allowlist, and private bucket verification.
7. Refund commission policy and already-paid seller clawback/negative-balance rules remain product-owner decisions.

## Safe next steps

- Keep both live projects unchanged.
- Complete a full main RPC authorization matrix and compare every RPC against frontend callers.
- Draft a forward-only migration proposal for an explicit admin role model, with backward-compatible handling and negative-path tests.
- Run all role/RLS tests only against a disposable database; do not use live Staging as a test fixture.
- Require canonical target selection, backup/reconciliation plan, and explicit approval before any live migration or grant changes.

## Evidence
- Live Staging project `gfayftyjrbpxnajxtcve`: table/column inventory, effective grants, RLS flags, and `pg_policy` predicates read-only.
- GitHub main migrations `20261220000100_core_marketplace.sql` through `20261220001000_seller_payout_maker_checker.sql`.
- Related crosswalk: `docs/STAGING_TO_MAIN_SCHEMA_CROSSWALK_2026-12-21.md`.
