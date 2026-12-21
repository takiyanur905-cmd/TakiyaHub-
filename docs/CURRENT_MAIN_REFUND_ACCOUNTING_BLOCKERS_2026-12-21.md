# Current Marketplace refund-accounting blockers — 2026-12-21

## Scope and evidence

This note describes the current Marketplace Live schema in Supabase project `botosranvfrifjfudbtc` as inspected read-only on 2026-12-21. It is not a migration or a release authorization.

The current public schema contains the Marketplace tables for profiles, seller applications, products, orders, order items, ledger accounts/transactions/entries, payment records, product files, order status events, seller payout requests/events, and seller application documents. It does not currently contain a refund-request/refund-review/refund-completion table or a refund lifecycle RPC.

The current payment-recognition RPC is:

`public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)`

It requires the trusted service role, validates the captured amount/currency/order, creates a verified payment record, posts a balanced ledger transaction, and allocates total Seller NET to each seller by gross line value using Largest Remainder with seller UUID as deterministic tie-break. It credits seller-specific BDT liability accounts. Under the currently approved 0% commission policy, the total Seller NET equals the captured order amount.

The current payout RPCs are:
- `request_seller_payout(bigint,text)`: locks the seller's active BDT liability account, reads its ledger balance, subtracts requested/approved payout reservations, and rejects requests exceeding the available amount.
- `admin_review_seller_payout(uuid,text,text,text)`: maker/checker approval and externally evidenced settlement; locks the same liability account and posts a balanced payout journal.

## Confirmed owner policy to preserve

- Seller NET is a seller payable liability, not Marketplace income.
- If a seller has already been paid and a later refund reverses earned Seller NET, a negative Seller Payable balance is permitted.
- Future verified Seller NET credits the same liability and therefore offsets the negative balance before additional payout availability exists.
- A refund reversal must lock the same seller liability account used by payout operations and must not consume amounts reserved by requested/approved payouts.
- Multi-seller allocation uses Largest Remainder with deterministic seller UUID tie-break.
- Each customer refund request applies to exactly one order item/product. Different products in the same order require separate requests, even when they share the same review class.
- Digital-product refund requests must be filed no later than seven calendar days after order creation at the same Asia/Dhaka local wall-clock time. Accessed digital files may require exception review, but that review path does not extend the filing deadline.
- A settled refund revokes digital download entitlement only for the refunded order item; other products in the same order retain their entitlement.

## Why the historical Staging refund SQL cannot be reused

The historical Staging branch uses a different schema generation (including `journal_lines`, `owner_user_id`, `account_code`, and legacy refund/payment entities). Current Marketplace uses `ledger_entries`, `seller_id`, `code`, `payment_records`, `orders`, and `order_items`. The Staging SQL is a policy/test reference only; it is not a safe migration source for current Main or Live.

## Required design before a current-Main refund implementation

1. Add an immutable payment/item allocation snapshot or equivalent deterministic calculation inputs so each refund can identify the exact seller gross and Seller NET portion being reversed.
2. Implement item-level refund request/review state and captured-payment cumulative reservation, with per-item caps and idempotency.
3. Obtain an explicit accounting decision for the debit side of refund approval/liability recognition. The current Marketplace chart of accounts must not be guessed or repurposed: the owner/accountant must choose contra-revenue/sales-returns versus an expense classification and approve the account code/type.
4. At provider-confirmed completion, settle the approved customer refund liability exactly once, and apply only the incremental cumulative Seller NET reversal to each seller's same BDT liability account.
5. During Seller NET reversal, lock the same seller liability row as payout, subtract open payout reservations, and permit a negative liability only for the already-paid-out debt-recovery case approved by the owner.
6. Future verified Seller NET should credit that same liability. Payout availability must remain limited to positive ledger balance less open payout reservations.
7. Add disposable full-schema PostgreSQL tests for partial-refund cumulative rounding, multi-seller allocation, duplicate/concurrent refund completion, refund-vs-payout race, reserved payout protection, negative Seller Payable after prior payout, and future NET debt offset.
8. Independently review all privileged RPC authorization paths and keep refund/payout/digital delivery release gates disabled until the applicable approvals and release checks pass.

## Independent authenticated RPC authorization review (read-only)

Read-only inspection of the current Live project's `pg_proc`, function definitions, function privileges, and `search_path` settings found 19 public SECURITY DEFINER functions:
- 14 are executable by `authenticated`.
- None is executable by `anon`.
- All 19 have a fixed empty `search_path`.
- The payment-recognition RPC `record_verified_order_payment(...)` is service-role-only and checks the JWT role claim.
- Trigger-only functions and `ledger_transaction_is_balanced(uuid)` are not executable by authenticated or anon roles.

A separate catalog query found only two non-SECURITY-DEFINER public functions with authenticated execute privilege: `guard_profile_update()` and `set_updated_at()`. Both are trigger-returning functions, not callable RPCs; `guard_profile_update()` is attached to the profiles table trigger, while `set_updated_at()` currently has no attached trigger. Both also have an empty `search_path`. The trigger-only classification was confirmed through `pg_trigger`.

### Future SECURITY DEFINER function default-privilege finding (read-only, 2026-12-22)

A fresh `pg_default_acl` and role-capability inspection found a separate future-exposure risk:
- Current public functions (23 total, including 19 SECURITY DEFINER) are all owned by `postgres`.
- The `postgres` role's public-schema default function ACL grants EXECUTE only to `postgres`.
- The `supabase_admin` role has a public-schema default function ACL that grants EXECUTE to `anon`, `authenticated`, and `service_role` (as well as the owner).
- `supabase_admin` is superuser and can CREATE in `public`; `postgres` is not a member of `supabase_admin`, so the ordinary `postgres` migration role cannot alter that role's default ACL through normal role membership.
- This does not show a currently exposed `supabase_admin`-owned function: none of the current public functions is owned by that role. It means a future function created under that role could inherit browser EXECUTE grants unless its ACL is explicitly narrowed.

**Release action:** Keep future public SECURITY DEFINER function creation under the reviewed `postgres` migration owner, or have a suitably privileged database administrator explicitly correct and verify `supabase_admin` default function privileges before using that role to create API-schema functions. Do not attempt a Live privilege change through the current workflow: this review was read-only, and the available `postgres` role lacks membership in `supabase_admin`. CI should continue checking effective ACLs on every created function. This finding is not a reason to revoke EXECUTE from the 14 intentionally user-facing RPCs; those need per-function authorization tests.

The 14 authenticated-callable functions reviewed were: `admin_advance_order`, `admin_review_seller_payout`, `apply_as_seller`, `can_read_digital_product_file`, `cancel_seller_payout_request`, `cancel_unpaid_order`, `create_order`, `get_entitled_product_file`, `get_seller_order_items`, `get_seller_payable_summary`, `is_admin`, `request_seller_payout`, `review_product_listing`, and `review_seller_application`.

### Findings and draft remediations

1. **Admin moderation NULL decision:** `review_product_listing` and `review_seller_application` use `IF NOT p_approve`; a NULL decision bypasses that condition and can fall through to the rejection branch without a valid reason. Draft PR #13 adds explicit NULL guards and disposable regression tests. Do not apply until separately approved.
2. **Seller Payable projection:** `get_seller_payable_summary` currently sums all active seller-owned ledger accounts by currency, rather than only the Seller Payable BDT liability. Draft PR #15 narrows it to active seller-owned BDT liability accounts and preserves the exact return type. Do not apply until separately approved.
3. **Inactive buyer digital entitlement:** `can_read_digital_product_file` and `get_entitled_product_file` validate purchase and seller status but the current Live definitions do not require the buyer profile to be active. Draft PR #17 adds that check to both paths. Do not apply until separately approved.
4. **Ownership-scoped cancellation:** `cancel_unpaid_order` updates only the caller's own pending-payment order; `cancel_seller_payout_request` updates only the caller's own requested payout. The authorization tests include cross-customer/cross-seller denial and owner-positive cases. These two functions do not independently check profile active status; this is a policy consistency question, not evidence of cross-account access.
5. **Admin payout review:** the RPC checks the current database Admin profile through `is_admin()`, requires a different Admin for settlement than the approver, validates an external transfer reference, locks the seller liability account, checks the ledger balance, and writes a balanced journal. Draft PR #14 adds a fail-closed settlement release lock; it intentionally blocks the settlement RPC while the release remains closed.
6. **Other user-scoped RPCs:** `create_order`, `apply_as_seller`, `request_seller_payout`, `get_seller_order_items`, and `get_seller_payable_summary` check the appropriate active role and/or scope records to `auth.uid()`. `admin_advance_order` uses the current database Admin check and validates allowed status transitions. `is_admin()` resolves role from the current profile rather than trusting JWT metadata.

PR #10 contains adversarial disposable-database tests for cross-customer order cancellation, cross-seller payout cancellation, seller/service-event ownership, Admin-only operations, stale Admin JWT revocation, seller application isolation, and positive authorized paths. Its tests do not constitute a hosted-domain or hosted-Auth test.

## Release and safety status

- This is documentation only.
- No Live DDL/DML, migration, feature-flag change, payment/refund/payout, provider action, deployment, or money movement was performed.
- Do not merge or apply this note as a migration.
- Do not enable refunds until the accounting classification and current-Main refund lifecycle are implemented and independently reviewed.


### Current Live chart-of-accounts snapshot (read-only, 2026-12-22)

A fresh read-only query inspected the current Marketplace `ledger_accounts` joined to `ledger_entries`. It found six platform-level active BDT accounts; every account had zero debit and zero credit entries at inspection time:

| Code | Account | Type | Current observed activity |
|---|---|---|---:|
| 1000 | Payment Clearing | Asset | 0 |
| 2000 | Seller Payable (platform-level control account) | Liability | 0 |
| 2100 | Customer Refund Payable | Liability | 0 |
| 2200 | Marketplace Retained Amount - Pending Classification | Liability | 0 |
| 4000 | Marketplace Commission Revenue | Income | 0 |
| 5000 | Payment Processing Expense | Expense | 0 |

The same read-only inspection confirmed that the current payment-recognition RPC credits account code `2200` only for the residual `captured amount - total Seller NET`. The currently approved 0% commission path requires total Seller NET to equal the captured amount, so that residual is zero under the present policy. The RPC explicitly describes 2200 as a retained liability pending fee/tax/shipping classification, not Marketplace income.

**Accounting boundary:** Account 2100 is already a customer-refund *liability* account, but that fact alone does not identify the correct debit-side classification for recognizing a refund. Account 4000 is commission income and 5000 is payment-processing expense; neither should be repurposed as refund debit without the owner/accountant's explicit accounting decision. The chart snapshot therefore confirms the existing unresolved question; it does not resolve it. No account was created, renamed, reclassified, or posted to.

The catalog and ledger-entry totals were read only. The six accounts were platform-level (`seller_id IS NULL`) in this snapshot; Seller Payable balances remain seller-specific liability accounts created by verified payment recognition when real seller earnings are posted.
