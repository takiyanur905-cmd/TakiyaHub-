# TakiyaHub — SECURITY DEFINER and digital entitlement audit (2026-12-21)

**Status: READ-ONLY AUDIT / DRAFT ONLY.** Audited primary Supabase project `botosranvfrifjfudbtc`. No SQL, grants, policies, frontend files, or feature flags were changed.

## Executive result

The 14 authenticated-callable SECURITY DEFINER functions were read in full. All use an empty `search_path` and qualify database objects with `public.` or `auth.`, reducing search-path substitution risk. The reviewed functions generally perform explicit user identity, role, ownership, seller-active, or admin checks. No direct unauthenticated (`anon`/PUBLIC) execute grant was found in the ACL inspection.

The Supabase advisor's 14 warnings are therefore not all confirmed vulnerabilities. They are a prompt for per-function authorization review, not a reason to blanket-revoke authenticated EXECUTE: customer and seller workflows depend on several of these RPCs.

## Function-by-function authorization notes

| Function | Observed authorization/control |
|---|---|
| `admin_advance_order` | Requires active admin via `is_admin()`; locks order; only permits paid→processing/completed and processing→completed; validates note length. |
| `admin_review_seller_payout` | Requires authenticated active admin; locks request; approve/reject only from requested; mark-paid only from approved; approver and payer must differ; requires external transfer reference; locks seller payable and posts balanced ledger journal. |
| `apply_as_seller` | Requires auth user and active profile; advisory lock per user; prevents seller/admin accounts and duplicate pending applications; validates required fields and identifier type. |
| `can_read_digital_product_file` | Requires auth user; parses product UUID; checks buyer ownership, paid/processing/completed order, verified full payment, published digital product and active seller. |
| `cancel_seller_payout_request` | Cancels only caller-owned requests in requested state. |
| `cancel_unpaid_order` | Cancels only caller-owned orders in pending_payment state. |
| `create_order` | Requires active customer role; validates JSON array, quantity, duplicate IDs, published product, active seller, BDT, self-purchase and totals; share-locks product and seller rows. |
| `get_entitled_product_file` | Requires auth user; returns files only for a published digital product with active seller and buyer's verified full-payment order. |
| `get_seller_order_items` | Requires active seller role; filters rows to `order_items.seller_id=auth.uid()`; limit 100. |
| `get_seller_payable_summary` | Requires active seller role; returns aggregate seller-owned active ledger balances. See hardening item below. |
| `is_admin` | Checks auth.uid() against an active profile with role admin. |
| `request_seller_payout` | Requires active seller; validates positive amount; locks seller liability account; subtracts requested/approved reservations; rejects amount above available signed balance. |
| `review_product_listing` | Requires active admin; locks pending listing; checks active seller; digital listing approval requires a real private Storage object in product folder. |
| `review_seller_application` | Requires active admin; locks pending application; on approval checks active profile and matching uploaded business credential; updates profile role to seller. |

## Findings and follow-up

### F-01 — Seller payable summary should explicitly scope liability and currency (LOW / hardening)

`get_seller_payable_summary()` currently sums all active ledger accounts with the caller's seller_id. It does not explicitly filter `account_type='liability'` and `currency='BDT'`. The payout request path does filter both. The current model appears to use seller-owned accounts as seller payable, but the summary contract should match the payout path to avoid future seller-linked asset/income accounts contaminating the displayed accrued payable.

**Suggested draft-only correction:** add `a.account_type='liability'` and `a.currency='BDT'` to the aggregate query and ensure the zero-row fallback remains BDT. Do not apply until a test verifies the exact function return type and frontend expectations.

### F-02 — Digital entitlement is order/product-wide, not refund-line-aware (MEDIUM / dependency)

Both `can_read_digital_product_file` and `get_entitled_product_file` require a verified payment record. Once a payment record becomes `partially_refunded`, the existing checks will no longer grant access to any product file in that order. This is conservative (it does not leak access after a refund), but it also means a partial refund for one line item can revoke access to other non-refunded digital products in the same order.

**Required design decision for refund integration:** use explicit refunded quantities/line allocations to decide entitlement per product; keep all access denied on full refund. Do not simply broaden access to `partially_refunded` payments, as that could restore access to refunded items.

### F-03 — Digital Storage access is folder-level (MEDIUM / verify object scope)

The private bucket SELECT policy grants access when the buyer passes `can_read_digital_product_file(foldername(name)[1])`. This is product-folder access, not an individual `product_files` row check. Seller uploads are limited to draft/pending_review/rejected product states, and product approval requires at least one real object, but a buyer can read all objects in the entitled product folder. Before launch, verify that every object in that folder is intended for the purchaser and that no private drafts, previews, or internal files share the folder.

**Safer future option:** separate purchaser-deliverable objects from seller working files, or make the Storage policy validate exact `product_files` object paths.

### F-04 — Advisor warnings require intentional grants, not blanket revocation (INFO)

ACL inspection found the 14 user-facing functions executable by `authenticated` and postgres, with no anon/PUBLIC EXECUTE. Trigger/helper functions are postgres-only; trusted payment posting is postgres/service_role-only. Keep intended authenticated RPCs available, and continue checking role/ownership logic as the application evolves.

## Refund integration implications

- Do not change payment status to `partially_refunded` and assume partial product access remains intact; current entitlement logic revokes all files for that order.
- Refund posting must serialize with payout operations by locking the same seller payable account rows in deterministic seller UUID order.
- Refund journal should debit seller payable for seller-net refund, debit marketplace commission income for commission reversal, and credit payment clearing for the total refund. Existing immutable ledger and unique transaction reference constraints support an append-only idempotent journal.
- Do not add a `refunds_payable` journal account without a separately verified accounting liability flow.
- No commission rate should be introduced; use recorded `orders.commission_minor` and line-item gross allocations.
- A customer refund should not be marked completed until an external provider refund reference/proof is recorded by an authorized administrator.

## Explicit non-actions

No migration, SQL patch, ACL change, RLS change, Storage policy change, frontend change, merge, or deployment was performed. No live refund or payout transactions were created. All conclusions are based on function definitions and policies as observed during this read-only audit.
