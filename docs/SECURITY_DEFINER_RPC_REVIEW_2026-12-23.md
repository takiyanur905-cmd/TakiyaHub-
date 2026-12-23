# TakiyaHub SECURITY DEFINER RPC review — 2026-12-23

## Scope

Reviewed the current working branch `work/full-website-code-generation-2026-12-23` against the final definitions in migrations 001–019, the account lifecycle migration, the payment/Seller NET migration, and the isolated delivery/refund draft used by CI. This is a source-level review plus reconciliation against disposable PostgreSQL security regression tests and a read-only live ACL/Storage inspection. The live inspection found that `service_role` had inherited explicit EXECUTE grants on the 14 browser RPCs despite anon/PUBLIC being denied. Rollback-only rehearsals verified two corrections before production migrations `20261223004834_restrict_service_role_rpc_execution` and `20261223005002_harden_public_function_default_privileges` were applied. Post-apply live verification confirmed the intended grants and owner-only defaults for future public functions.

The base Marketplace exposes 14 authenticated-callable SECURITY DEFINER RPCs. The disposable CI schema adds one draft-only authenticated RPC (`seller_record_service_event`), so its ACL allowlist correctly expects 15. The latter is not represented as a live migration.

## Function-by-function review

| RPC | Identity / authorization | Data boundary and safety checks | Result |
|---|---|---|---|
| `is_admin()` | Resolves the caller from `auth.uid()`; requires an active profile with role admin. | No caller-supplied user ID; stale JWT role claims do not grant admin rights. | Pass |
| `apply_as_seller(text,text,text,text,text,text)` | Requires authenticated, active account; excludes seller/admin roles. | Per-user advisory lock; validates required fields and business identifier type/value; prevents duplicate pending application. | Pass |
| `review_seller_application(uuid,boolean,text)` | Requires current active admin through `is_admin()`. | Locks pending application and target profile; requires active target and matching credential evidence whose private Storage object exists at the expected user/application path; records reviewer. | Pass |
| `review_product_listing(uuid,boolean,text)` | Requires current active admin. | Locks pending listing; digital-file approval checks registered private object and Storage metadata against listing metadata. | Pass |
| `create_order(jsonb)` | Requires active customer; seller/admin cannot use customer checkout. | Validates JSON shape, 1–20 unique products, quantity bounds, published products, active sellers, BDT, no self-purchase; locks product/seller rows and derives prices/totals server-side. | Pass |
| `cancel_unpaid_order(uuid)` | Requires authenticated owner of the order. | Conditional update only for caller-owned pending-payment order; update predicate makes concurrent cancellation safe. | Pass |
| `admin_advance_order(uuid,order_status,text)` | Requires current active admin. | Locks order; permits only paid→processing/completed and processing→completed; bounds audit note; status trigger records transition. | Pass |
| `get_seller_order_items()` | Requires active seller. | Returns only rows with `seller_id=auth.uid()`; bounded to 100. | Pass |
| `get_seller_payable_summary()` | Requires active seller. | Aggregates only caller's seller-liability ledger account(s); does not expose other sellers' balances. | Pass |
| `request_seller_payout(bigint,text)` | Requires active seller. | Locks caller's BDT payable account; computes ledger balance and existing requested/approved reservations; rejects non-positive or over-available amount. | Pass |
| `cancel_seller_payout_request(uuid)` | Authenticated caller must own the request. | Cancels only caller-owned requests still in requested state; returns false for non-matching/advanced request. | Pass |
| `admin_review_seller_payout(uuid,text,text,text)` | Requires current active admin. | Locks payout; allowlists approve/reject/mark_paid; requires reason for rejection; approval is recorded; a different admin must settle; validates external reference and payable balance; posts balanced ledger journal; trigger appends status event. | Pass |
| `can_read_digital_product_file(text)` | Requires authenticated active customer. | Parses product UUID defensively; verifies caller-owned paid order, verified/partially-refunded payment, current product/seller eligibility, and no settled refund for that specific order item. | Pass |
| `get_entitled_product_file(uuid)` | Requires authenticated active customer. | Returns file metadata only for caller-owned paid entitlement; checks item-level settled refund and eligible published/approved archived listing state. | Pass |

## Restricted SECURITY DEFINER functions and helpers

- `record_verified_order_payment(...)`: service-role-only trusted payment posting RPC. Current migration uses the JWT role claim, validates order state, exact amount/currency, payment-reference idempotency, Seller NET allocation, deterministic Largest Remainder distribution, retained-liability treatment, and balanced journal. It still depends on a trusted backend verifying provider signatures and actual settlement before calling it.
- `record_digital_access_grant(...)`: service-role-only helper in the isolated delivery/refund schema.
- `order_item_has_settled_refund(uuid)`: restricted internal helper used by item-level entitlement checks.
- Trigger-only functions (profile creation, order status capture, payout event capture and immutable-event guards) are not browser RPCs. Their execute grants are revoked from browser roles.
- `ledger_transaction_is_balanced(uuid)` is an internal helper and is not executable by anon/authenticated clients.

## Cross-cutting checks

- Fixed empty `search_path` is set on reviewed SECURITY DEFINER functions; object references are schema-qualified.
- Browser-executable RPC grants are explicitly allowlisted. `PUBLIC` and `anon` execution are denied. Internal and trusted-backend functions are not exposed as browser RPCs.
- Production migration `20261223004834` removes `service_role` EXECUTE from the 14 authenticated browser RPCs.
- Production migration `20261223005002` removes default `PUBLIC` EXECUTE for future `postgres`-owned functions and revokes default `anon`, `authenticated`, and `service_role` EXECUTE in `public`. A transaction-only probe confirmed future functions default to owner-only. Existing intended RPC grants remain unchanged.
- Admin checks query the authoritative profile, not JWT role claims, so role revocation is effective without relying on token refresh.
- Ownership checks use `auth.uid()`; caller-provided IDs cannot select another customer's order, another seller's order items/payable, or another seller's payout request.
- Critical mutations use row locks or conditional updates; payout request reservation serializes on the seller payable account.
- Payment, refund completion, payout transfer, and digital-file delivery remain subject to their separate trusted-backend/provider release gates. Passing RPC authorization review does not authorize live money movement.

## Findings and disposition

No confirmed privilege-escalation, cross-user IDOR, unsafe search-path, or unintended anon/PUBLIC browser EXECUTE path was found in the 14 base Marketplace RPCs. A live least-privilege mismatch was found: `service_role` also had EXECUTE on those 14 RPCs. Migrations `20261223004834` and `20261223005002` corrected this without changing authenticated access. Post-apply assertions passed with 14 authenticated RPCs, zero anon grants, zero service-role grants on those browser RPCs, and the trusted payment RPC still executable by `service_role`. A rolled-back probe verified future public functions receive no PUBLIC/anon/authenticated/service_role EXECUTE by default. The previously documented main-schema payment accounting issue is superseded in the branch by the Seller NET / zero-commission migration; it remains a deployment/reconciliation gate because that migration has not been applied to the canonical live database.

No speculative SQL rewrite was made: changing a SECURITY DEFINER body without a reproducible defect could weaken the established contract. The existing adversarial JWT, stale-admin, account lifecycle, ACL, full-schema, payout, and item-level refund/delivery runtime tests remain the regression evidence. The full CI workflow must pass on the commit containing this review document and the new migration before phase 4 is marked complete.

## Explicit boundaries

- The production ACL-only migration `20261223004834` was applied; no tables, user data, payment state, or Storage objects were modified.
- No GitHub PR was merged and no website was deployed.
- No provider payment, refund, payout transfer, or digital download was initiated.
