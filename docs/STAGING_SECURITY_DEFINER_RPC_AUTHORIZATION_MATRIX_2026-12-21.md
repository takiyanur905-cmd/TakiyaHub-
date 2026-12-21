# Staging SECURITY DEFINER RPC Authorization Matrix (2026-12-21)

> Historical read-only snapshot of the live Staging functions on 2026-12-21. The later branch draft contains proposed maker-checker/refund fixes tested only in disposable PostgreSQL fixtures; it does not alter the live functions or supersede the live findings below. Re-run the live inventory after canonical project access is restored.

## Scope and method

Read-only inspection of live Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`), public schema. The inventory enumerated exact `regprocedure` signatures where `prosecdef=true` and the effective role `authenticated` has EXECUTE. Function bodies were read from `pg_get_functiondef`; effective `anon` EXECUTE was checked separately.

This is a static authorization review, not proof of runtime behavior. No RPC was invoked as a real user, no grants/policies/functions were changed, and no migration was applied.

## Inventory result

- Authenticated-callable SECURITY DEFINER functions: **32**.
- Anon-callable among those functions: **0**.
- Functions without a fixed `search_path` setting: **0**.
- Functions with an explicit `auth.uid() IS NULL` guard: **24**.
- One function has no `auth.uid()` reference: `list_published_digital_products()`; its body returns only published catalogue fields, is gated by the enabled feature flag, and is not executable by `anon`.
- The remaining functions without a literal `auth.uid() IS NULL` pattern still bind identity through a local `auth.uid()` variable or compare the requested user ID to `auth.uid()`; see the identity-helper notes below.

## Function authorization matrix

### Admin / privileged workflows (16)

| Function | Static role boundary | Main safety observations |
|---|---|---|
| `admin_affiliate_reconciliation()` | `super_admin, finance_admin, analyst` | Read-only aggregates; identity and role checked. |
| `admin_campaign_reconciliation()` | `super_admin, finance_admin, analyst` | Read-only payment/journal reconciliation. |
| `admin_complete_refund(uuid,text,text,text)` | `is_finance_admin()` | Locks refund/payment/order; requires provider reference, proof and reason; **live partial-refund commission delta bug and missing distinct completion actor remain release blockers**. |
| `admin_finance_reconciliation()` | `super_admin, finance_admin, analyst` | Read-only financial aggregates and journal imbalance count. |
| `admin_list_affiliate_programs(text,integer,integer)` | `super_admin, content_admin, seller_admin` | Bounded pagination and status allowlist. |
| `admin_list_paid_campaigns(text,integer)` | `super_admin, content_admin, finance_admin` | Bounded listing; includes campaign/payment state. |
| `admin_list_seller_applications(text,integer,integer)` | `super_admin, seller_admin` | Bounded queue; returns seller contact/application fields. |
| `admin_list_users(text,integer,integer)` | `super_admin, support_admin, seller_admin` | Phone is returned/searchable only for super/support admins; bounded pagination. |
| `admin_moderate_listing(text,uuid,text,text)` | `super_admin, content_admin, seller_admin` | Dynamic SQL uses a hard-coded table/owner-column allowlist; still requires adversarial runtime tests for each allowlisted target and decision. |
| `admin_review_affiliate_program(uuid,text,text)` | `super_admin, content_admin, seller_admin` | Row lock and role gate. |
| `admin_review_paid_campaign(text,uuid,text,text)` | `super_admin, content_admin, finance_admin` | Row lock and role gate; campaign-type allowlist. |
| `admin_review_payment(uuid,text,text)` | `is_finance_admin()` | Row locks, valid state/amount/evidence checks; does not yet complete seller-payable ledger lifecycle. |
| `admin_review_payout(uuid,text,text,text)` | `is_finance_admin()` | Row lock and state/proof checks; **live maker-checker actor separation is missing**. |
| `admin_review_refund(uuid,text,text)` | `is_finance_admin()` | Row lock; requester cannot approve own refund. |
| `admin_review_seller(uuid,text,text)` | `super_admin, seller_admin` | Row lock and self-review guard. |
| `admin_set_user_role(uuid,text,boolean)` | `super_admin` only | High-impact role grant/revoke; runtime tests must prove non-super-admin denial and allowed role values. |

### User / seller / commerce workflows (16)

| Function | Static identity boundary | Main safety observations |
|---|---|---|
| `affiliate_commission_statement()` | Uses local `auth.uid()`; rejects null; filters by referrer user ID. | User-scoped statement. |
| `attribute_affiliate_order(uuid,text)` | Requires signed-in user; order must belong to caller. | Locks click; blocks self-referral, reused click and duplicate order attribution. |
| `create_affiliate_click(uuid,text)` | Requires signed-in user; referrer is caller. | Active program, self-referral block, token-hash format validation. |
| `create_digital_product_order(uuid,uuid)` | Assigns caller from `auth.uid()`; rejects null. | Published product, feature flag, self-purchase block, checkout-key idempotency. |
| `current_user_roles()` | Queries roles only for `auth.uid()`. | Null identity returns no rows; no cross-user input. |
| `has_any_role(text[])` | Queries roles only for `auth.uid()`. | Null identity returns false; role helper. |
| `is_approved_seller(uuid)` | Requested ID must equal `auth.uid()`. | Requires seller role and approved seller profile. |
| `is_finance_admin()` | Queries roles only for `auth.uid()`. | True only for super_admin or finance_admin. |
| `list_published_digital_products()` | No caller identity check; anon EXECUTE is false. | Returns only published catalogue fields (no file path/private delivery fields), feature-flag gated, max 100. Review intentionally if public catalogue access is later required for anon. |
| `request_campaign_checkout(text,uuid,text)` | Requires signed-in user; campaign owner must equal caller. | Advisory lock and row lock; campaign type and idempotency key validated. |
| `request_refund(uuid,bigint,text,text)` | Requires signed-in user; payment/order customer must equal caller. | Locks rows; caps request to remaining captured amount; idempotency/amount checks. |
| `request_seller_payout(bigint,text,text,text)` | Requires signed-in approved seller; seller is caller. | Locks and reserves outstanding payable; idempotency protections. |
| `seller_commission_statement()` | Uses local `auth.uid()`; rejects null; requires seller role. | Aggregates only caller's commission and payout rows. |
| `seller_deliver_digital_product(uuid,uuid,text,text)` | Requires signed-in seller; order/product/storage object must belong to caller. | Row lock, private bucket object ownership/path check, paid order and product-version checks; delivery uniqueness. |
| `submit_campaign_manual_payment(uuid,text,text)` | Requires signed-in user and campaign ownership. | Row lock/state checks; manual payment evidence submission only. |
| `submit_seller_application(text)` | Requires signed-in user; writes application for caller only. | Input bounds and lifecycle-state guard. |

## Identity-helper review

- `current_user_roles()`, `has_any_role(text[])`, and `is_finance_admin()` query `user_roles` using `auth.uid()`; with no authenticated subject they return no role / false.
- `is_approved_seller(uuid)` explicitly requires the argument to equal `auth.uid()`; callers cannot ask it to validate another user's seller status.
- `affiliate_commission_statement()` and `seller_commission_statement()` bind all statement rows to the current user.
- `list_published_digital_products()` is the only function with no `auth.uid()` reference. Its current effective ACL excludes `anon`; the returned columns are public listing data only.

## Release actions still required

1. Build a runtime negative/positive authorization matrix with separate customer, seller, support, seller-admin, content-admin, finance-admin and super-admin JWT identities. Include anonymous calls and role revocation/token-refresh behavior.
2. Exercise every admin RPC with a wrong-role user and every user RPC with a second user's IDs to test BOLA/IDOR denial.
3. Test `admin_moderate_listing` dynamic SQL across each allowlisted table and invalid table/decision inputs.
4. Keep the payout/refund release gate closed until distinct-actor maker-checker controls are deployed and tested on the canonical schema.
5. Fix the cumulative partial-refund commission delta bug and post the complete seller payable / payout journal lifecycle before enabling financial settlement.
6. Keep digital transfer disabled until Storage object ownership, buyer entitlement, expiry, download-limit, MIME restrictions and origin-restricted CORS pass runtime tests.

## Explicitly not done

- No live SQL DDL/DML, grants, RLS changes, function replacement, or Edge Function deployment.
- No test calls using real user JWTs.
- No payout, refund, payment, or digital delivery operation.
- No project creation/deletion, plan upgrade, or paid service.

## Evidence

- Live Staging project catalog/function-body read, 2026-12-21.
- Related report: `docs/COMBINED_RELEASE_AUDIT_2026-12-21.md`.
- Existing disposable test workflow: `.github/workflows/quality.yml`.
