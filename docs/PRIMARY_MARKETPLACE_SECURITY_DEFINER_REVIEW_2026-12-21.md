# Primary TakiyaHub Marketplace SECURITY DEFINER review — 2026-12-21

## Scope and method

Read-only inspection of public SECURITY DEFINER function definitions and effective role privileges in Supabase project `TakiyaHub` (`botosranvfrifjfudbtc`) after Marketplace migrations 001–012. No function, grant, policy, table, or data was changed during this review. No RPC was invoked with a real end-user JWT.

## Inventory

The catalog contains 19 public SECURITY DEFINER functions:
- 14 callable by `authenticated`.
- 1 trusted-backend RPC callable by `service_role` only.
- 3 trigger functions not callable by browser roles.
- 1 internal ledger helper not callable by browser roles.
- 0 callable by `anon`.
- All 19 have a fixed empty `search_path`.

### Authenticated-callable RPC review

| RPC | Static authorization boundary | Main checks observed |
|---|---|---|
| `admin_advance_order(uuid,order_status,text)` | `is_admin()` | Locks order; permits only paid→processing/completed and processing→completed; bounds note length. |
| `admin_review_seller_payout(uuid,text,text,text)` | Authenticated active admin via `is_admin()` | Locks request; validates state/action; requires different admin for settlement; requires external transfer reference; checks Seller Payable balance and balanced journal. |
| `apply_as_seller(text,text,text,text,text,text)` | Signed-in active customer; rejects seller/admin | Per-user advisory lock; validates fields and business identifier; blocks duplicate pending application. |
| `can_read_digital_product_file(text)` | Signed-in buyer identity | Requires matching paid order, verified full-amount payment, published digital product, active seller; invalid UUID returns false. |
| `cancel_seller_payout_request(uuid)` | Caller must own request | Updates only caller's requested payout; no cross-user identifier path. |
| `cancel_unpaid_order(uuid)` | Caller must own order | Cancels only caller's pending-payment order. |
| `create_order(jsonb)` | Signed-in active customer | Validates item count, quantities, duplicates, published products, active sellers, self-purchase and BDT; derives prices and totals server-side. |
| `get_entitled_product_file(uuid)` | Signed-in buyer identity | Returns file metadata only for a published digital product with a verified paid order belonging to caller. |
| `get_seller_order_items()` | Active seller only | Filters order items by `seller_id=auth.uid()`; bounded result set. |
| `get_seller_payable_summary()` | Active seller only | Reads only the caller's seller liability account balance. |
| `is_admin()` | Identity-bound helper | Returns true only for the caller's active admin profile. |
| `request_seller_payout(bigint,text)` | Active seller only | Locks caller's Seller Payable account; reserves open requests; rejects amount above available positive balance. |
| `review_product_listing(uuid,boolean,text)` | `is_admin()` | Locks pending listing; requires active seller; digital listing approval checks the actual private Storage object. |
| `review_seller_application(uuid,boolean,text)` | `is_admin()` | Locks pending application; requires active account and matching credential evidence before approval; records reviewer and promotes role. |

### Restricted/internal SECURITY DEFINER functions

| Function | Effective boundary |
|---|---|
| `record_verified_order_payment(uuid,text,text,bigint,bigint,text)` | `service_role` only; anon and authenticated cannot execute. It still depends on a trusted backend verifying provider signatures, amount, currency, and idempotency. |
| `capture_order_status_change()` | Trigger-only; writes order status audit events. |
| `capture_seller_payout_event()` | Trigger-only; captures payout status transitions in the event log. |
| `handle_new_user()` | Auth trigger-only; creates a profile with default customer role. |
| `ledger_transaction_is_balanced(uuid)` | Internal helper; not callable by anon/authenticated. |

## Findings and limitations

1. Static identity, role, ownership and state guards were observed in the 14 authenticated-callable RPCs. This does not prove all adversarial runtime paths are safe.
2. Payout approval and settlement use distinct administrator identities in the function body; the approving actor cannot mark the same payout paid.
3. Seller application approval requires evidence matching the declared business identifier type.
4. Digital download entitlement checks the caller's paid order and current listing/seller state. Real Storage object ownership, expiry, MIME, and download-limit behavior still need browser/API tests.
5. The trusted payment RPC uses the deprecated `auth.role()` check for `service_role`; keep the endpoint inaccessible to browser roles and verify the current platform behavior in a disposable runtime test before provider integration.
6. The current main-schema payment accounting does not match the owner's confirmed Seller NET policy: it treats `p_commission_minor` as Marketplace fee income, whereas Seller NET must be the seller liability and the residual must remain an unclassified liability. The separate Staging draft targets a different schema generation. This is a release blocker, not a reason to blanket-revoke the payment RPC.
7. Multi-seller NET allocation and main-schema refund journal/delta behavior remain unresolved. Do not enable payment, refund, payout, or digital transfer until these are implemented and tested.
8. Real JWT tests have not been performed for customer, seller, inactive account, admin, wrong-role, cross-user IDs, role revocation/token refresh, or two-admin separation. Independent security review is still required.

## CI guard and inventory reconciliation — 2026-12-22

The Live catalog snapshot above remains a 14-authenticated-RPC inventory for the canonical Marketplace migration state. The disposable full-schema CI workflow has a deliberately broader schema: before it runs `security_definer_rpc_acl_runtime.sql`, it applies the review-only `supabase/ops/drafts/delivery_evidence_eligibility_2026-12-21.sql` file. That draft adds a fifteenth authenticated-callable SECURITY DEFINER RPC:

- `seller_record_service_event(uuid,text,text,text)` — assigned active seller or admin only; verifies paid/processing order state, service delivery type, seller ownership, and refund reservation; enforces one start and one completion event; writes an append-only service delivery event. It has an empty `search_path`, revokes EXECUTE from `PUBLIC`, `anon`, and `authenticated` before granting EXECUTE to `authenticated`.

Accordingly, the ACL test's expected count of **15** is correct for the expanded disposable CI schema. It is not evidence that this RPC exists in the Live catalog or that the draft has been applied to Live. The earlier CI summary of 14 described the base Marketplace inventory and omitted this draft-only extension; that wording is now superseded by this scope distinction.

The full-schema disposable PostgreSQL Release Gate asserts:
- every public SECURITY DEFINER function has a fixed `search_path`;
- no public SECURITY DEFINER function is executable by `anon` (including inherited PUBLIC privileges);
- exactly 15 expected RPCs from the base schema plus the delivery-evidence draft are executable by `authenticated`;
- the trusted payment posting RPC and digital-access-grant RPC remain service-role-only.

These assertions are structural safeguards. They do not replace the runtime tests and independent review listed above. The delivery-evidence file remains a draft and must not be treated as a Live migration.


## Fresh live catalog and Advisor verification — 2026-12-21

Read-only checks against the canonical project after Marketplace migrations 001–012 confirmed:

- 14 public Marketplace tables have RLS enabled; zero public tables without RLS.
- Auth user count is zero, and there are no live orders, payment records, ledger transactions, ledger entries, or payout requests. Real user JWT testing cannot be performed against existing live accounts because none exist.
- Both Marketplace Storage buckets are private. Seller application evidence is restricted to PDF/JPEG/PNG and 10 MiB. The product-file bucket is private and 50 MiB, but its live `allowed_mime_types` is NULL; there are currently zero objects in either bucket.
- Storage policies are owner/admin/entitlement scoped by bucket and object path. This is source/catalog evidence only; no real upload, signed URL expiry, MIME rejection, or download was exercised.
- Supabase Security Advisor reports 14 authenticated-callable SECURITY DEFINER functions. This matches the source/ACL inventory above; the warning is expected for RPC endpoints whose bodies enforce authorization. Do not revoke all authenticated EXECUTE grants indiscriminately.
- The reviewed 14 Marketplace SECURITY DEFINER functions have no anon EXECUTE grant. The trusted payment posting function remains service-role-only.
- Supabase Performance Advisor reports 17 foreign keys without covering indexes. These are performance findings, not proof of an authorization bypass; review actual query patterns before adding indexes.

## Live-versus-branch boundary

The live project migration history ends with Marketplace migration 012. Branch migration 013 updates payment accounting to the owner-approved Seller NET / 0% commission contract and switches the trusted role check to `auth.jwt()`; it is not applied to Live. The new Main-schema refund lifecycle and product Storage MIME allowlist are also review drafts only.

The live payment RPC still belongs to the pre-013 migration generation and uses the older `auth.role()` check noted above. Keep payment disabled until the reviewed forward migration is separately approved, applied to a dedicated validated environment, and tested with a trusted backend. No provider is connected and no payment/refund/payout money movement is enabled.
