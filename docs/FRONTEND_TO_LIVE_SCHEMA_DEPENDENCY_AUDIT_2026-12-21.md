# Frontend-to-Live-Schema Dependency Audit — 2026-12-21

## Scope
Read-only review of the current `main` branch `app.js` and the previously recorded live Staging catalog/crosswalk. No application code, live database, Auth, Storage, grants, RLS, payment, payout, or refund state was changed.

## Frontend table dependencies observed in `app.js`

| Frontend table | Operations / columns used | Main contract status | Live Staging status | Release consequence |
|---|---|---|---|---|
| `profiles` | select `display_name,role,is_active` by Auth user id | Expected | Staging has `display_name/phone`, role rows in `user_roles`, no `profiles.role/is_active` | Login/profile and UI role routing cannot be assumed to work on Staging. |
| `seller_applications` | read owner/admin queue; fields `user_id,shop_name,status,review_note,created_at,legal_name,description,contact_phone` | Expected | Staging has `seller_profiles`, not equivalent application lifecycle | Seller application UI is not schema-compatible. |
| `products` | public catalog; seller listings; admin queue; insert listing; fields include `title,summary,category,price_minor,delivery_type,status,published_at,seller_id` | Expected | Staging has `digital_products` with different shape and `price_paisa` | Catalog/listing/admin moderation calls cannot run unchanged. |
| `product_files` | seller metadata read/upsert; object path, original name, MIME, size, uploader | Expected | Staging stores file path on `digital_products` and uses separate delivery bucket/model | No safe automatic mapping; keep file upload/download disabled. |
| `orders` | customer order history and admin order queue; `order_number,status,total_minor,customer_id,created_at` | Expected | Staging order header uses `seller_id`, feature metadata, `*_paisa` and different model | Order history/admin queue is incompatible without transformation. |
| `order_items` | customer item read by order id | Expected | Missing in Staging | Do not derive line items from JSON metadata. |
| `seller_payout_requests` | seller payout history and admin queue; status, amount, actor/evidence timestamps | Expected | Staging has `payouts` and `payout_reviews` | Payout UI is incompatible; settlement remains disabled. |
| `order_status_events` | admin order event history | Expected | No exact equivalent confirmed | Preserve Staging history via an explicit event mapping; do not discard. |

## RPC dependencies observed in `app.js`

| RPC | Called by | Main contract | Staging compatibility |
|---|---|---|---|
| `get_seller_payable_summary` | Seller account | Main payable summary | Different journal/accounting schema; no drop-in compatibility established. |
| `get_seller_order_items` | Seller account | Normalized order-item view | Staging lacks normalized `order_items`; incompatible. |
| `create_order` | Customer checkout request | Accepts `p_items` product/quantity array | Staging has single-seller order model; incompatible. |
| `apply_as_seller` | Seller application | Main application model | Staging `seller_profiles` lifecycle differs. |
| `request_seller_payout` | Seller payout request | Main minor-unit payout request | Staging payout model differs. |
| `cancel_seller_payout_request` | Seller cancellation | Main payout request state model | Staging payout model differs. |
| `admin_review_seller_payout` | Admin payout review | Main two-person settlement migration | Staging has a separate RPC and different actor/evidence model; no direct compatibility. |
| `cancel_unpaid_order` | Customer order cancellation | Main order lifecycle | Staging status model differs. |
| `admin_advance_order` | Admin order progression | Main order lifecycle/event model | Staging lifecycle differs. |
| `review_seller_application` | Admin seller review | Main application lifecycle | Staging seller profile lifecycle differs. |
| `review_product_listing` | Admin listing review | Main products/status model | Staging digital product moderation differs. |
| `get_entitled_product_file` | Customer file access | Main product_files and private bucket contract | Staging uses a different download Edge Function/bucket; disabled in frontend. |

## Auth and frontend authorization observations

- Frontend uses Supabase Auth `getSession`, `onAuthStateChange`, `signUp`, `signInWithPassword`, `resetPasswordForEmail`, `updateUser`, and `signOut`.
- UI profile lookup expects a single `profiles` row containing `role` and `is_active`. The UI shows Admin controls only when `profile.role === 'admin'` and `is_active` is true. This is not a safe adapter for Staging's multi-row `user_roles` model.
- UI role checks are presentation gates only; server-side RPC authorization and RLS must remain authoritative.
- `config.js` is blank in the repository. The app intentionally fails closed until the public Supabase URL and anon/publishable key are configured. Never place a service-role key in browser config.
- Password recovery requires a real Auth email/redirect/browser round trip; no live identity test was performed by this audit.

## Disabled and missing workflows

- `PAYOUT_SETTLEMENT_ENABLED = false`; the UI blocks recording a completed transfer until the approved two-person control is deployed and verified. The database routine records an already-completed external transfer; it does not send money.
- `DIGITAL_FILE_TRANSFER_ENABLED = false`; both seller upload and customer download are blocked.
- The visible customer order flow only creates an unpaid order request. The current `app.js` does not expose a complete payment collection/webhook verification flow or customer refund request/approval UI.
- `admin.html` remains a demo-data prototype, not a live admin console.

## Required next work (no live mutation authorized)

1. Choose one canonical target schema. Current main contract and live Staging are not interchangeable.
2. Define an explicit role mapping between Staging `user_roles` and the main `profiles.role/is_active` contract; preserve role history and avoid granting generic admins finance powers.
3. Map seller applications and products with lossless source IDs/provenance; identify fields that cannot be reconstructed.
4. Design order/order-item migration from source facts only. Do not invent item-level detail from unvalidated metadata.
5. Reconcile `paisa` to `minor` only after confirming units, rounding and historical totals for every monetary table and journal.
6. Reconcile payout/refund actor history and all ledger accounts/entries; preserve immutable journal triggers and balance guards.
7. Add disposable integration tests for every frontend query/RPC against the chosen schema, then browser tests using distinct customer, seller, finance-admin A and finance-admin B identities.
8. Only after owner approval, backup/rollback plan and a successful preflight should a live migration be considered.

## Release decision
**Not production-ready.** This audit confirms the current frontend is written against the GitHub main schema contract, not the live Staging schema generation. Do not point the current frontend at Staging by changing only the URL/key. Keep payout settlement and digital transfers disabled.
