# TakiyaHub frontend-to-database integration review — 2026-12-20

## Scope

Read-only source review of `main` branch files `index.html`, `app.js`, and `config.js` in `takiyanur905-cmd/TakiyaHub-`. Compared the visible frontend contract with the previously captured live Supabase schema findings. No source code, database, deployment, configuration, payment, or account was changed.

Source revisions reviewed:
- `app.js` blob: `653ba6c87559387fd81d508a24199c304b35fa76`
- `index.html` blob: `84103e61352559e4ca7b72ddb42893624d29cbdd`
- `config.js` blob: `cb98a58f1c0df5c9c111c5d7b60bb77471c3b287`

## Frontend contract inventory

### Auth and profile
- Supabase browser client uses `cfg.supabaseUrl` and `cfg.supabaseAnonKey`.
- Signup, password login, password reset, password update, session read, signout, and auth-state listener are present.
- Profile read: `profiles(display_name, role, is_active)`, filtered by `id = auth user id`.
- Admin UI visibility depends on `profiles.role = 'admin'` and `is_active = true`.

### Direct table reads/writes
- `profiles`: display name, role, active flag.
- `seller_applications`: user's applications and pending admin queue; expected fields include `user_id, legal_name, shop_name, description, contact_phone, status, review_note, created_at`.
- `products`: public published catalogue; seller's listings; admin pending-review queue; seller product insert. Expected fields include `seller_id, title, slug, summary, description, category, price_minor, delivery_type, status, published_at, rejection_note`.
- `product_files`: file metadata read/upsert; expected `product_id, object_path, original_name, mime_type, byte_size, uploaded_by`.
- `orders`: customer order history and admin order queue; expected `customer_id, order_number, status, total_minor, created_at`.
- `order_items`: product snapshots for paid/processing/completed orders.
- `seller_payout_requests`: seller payout history and admin requested/approved queue.
- `order_status_events`: admin order history.
- Storage bucket expected by frontend: private `takiya-product-files`.

### RPC calls and arguments
| RPC | Frontend purpose / arguments |
|---|---|
| `get_seller_payable_summary()` | Seller payable summary |
| `get_seller_order_items()` | Seller's order line items |
| `get_entitled_product_file(p_product_id)` | Download entitlement lookup |
| `create_order(p_items)` | Create one-item unpaid order |
| `apply_as_seller(p_legal_name,p_shop_name,p_description,p_contact_phone)` | Seller application |
| `request_seller_payout(p_amount_minor,p_seller_note)` | Seller payout request |
| `cancel_seller_payout_request(p_request_id)` | Cancel requested payout |
| `admin_review_seller_payout(p_request_id,p_action,p_admin_note,p_transfer_reference)` | Approve/reject/mark paid |
| `cancel_unpaid_order(p_order_id)` | Cancel unpaid customer order |
| `admin_advance_order(p_order_id,p_next_status,p_note)` | Admin order state transition |
| `review_seller_application(p_application_id,p_approve,p_note)` | Admin seller review |
| `review_product_listing(p_product_id,p_approve,p_note)` | Admin product review |

## Confirmed release blockers and integration risks

1. **Database target is not currently compatible.** The live primary project `botosranvfrifjfudbtc` currently has only the legacy game/wallet/referral tables and lacks the marketplace tables the frontend directly reads. The frontend cannot work against that primary schema as-is.
2. **Staging is not a drop-in substitute.** Staging has a different marketplace model (for example, `seller_profiles`, `digital_products`, `payouts`, and paisa-based finance records), while this frontend expects `seller_applications`, `products`, `seller_payout_requests`, and `amount_minor`. Its RPC names and arguments also differ. Do not point this frontend at staging or merge the staging model without an explicit canonical schema decision.
3. **Browser configuration is intentionally blank.** `config.js` has empty Supabase URL and public anon key. The app will stop before client creation and show a setup notice. Do not place a service-role/secret key in this file.
4. **One-admin payout UI conflicts with maker-checker requirement.** Admin queue presents Approve/Reject for requested payouts and a Mark Paid button for approved payouts. The same UI/session can execute both steps. This must be redesigned so a different authorized finance user settles an approved payout, with distinct actor fields and immutable review history.
5. **The UI's Mark Paid action is an accounting confirmation, not a transfer.** It calls a database RPC with an external transfer reference. It does not call bKash, Rocket, Nagad, a bank, or a payout provider. The UI text correctly tells the operator to send and verify externally first, but actual payout is not automated or provider-verified.
6. **Digital file download path is not the staging Edge Function flow.** The frontend calls `get_entitled_product_file` then creates a 60-second signed URL directly from `takiya-product-files`. Staging's reviewed delivery function instead uses `digital-deliveries` and a JWT-verified Edge Function/finalizer. These are different security contracts and must not be mixed.
7. **Upload checks are incomplete at the browser layer.** The frontend limits file size to 50 MiB but does not enforce a MIME allow-list or inspect file signatures. Server-side validation and bucket restrictions remain necessary; browser checks are not a security boundary.
8. **Frontend tests are not runtime evidence.** No live browser smoke test, authenticated role test, upload/download test, order lifecycle test, or payout lifecycle test was run. Blank configuration and schema mismatch prevent claiming the app is live-integrated.

## Safe behavior already visible in the UI

- Order creation explicitly tells the customer the order is unpaid and not confirmed.
- Payment gateway is not wired into this frontend.
- Seller payout history labels accrued payable as accounting, not automatic payout.
- Admin text says the Mark Paid button does not itself send money.
- Footer states real payment/order/file delivery remain disabled until the Release Gate passes.
- `config.js` explicitly warns not to put a service-role key in the browser.

## Required work before integration

1. Choose and approve one canonical marketplace schema: current main migrations, staging schema, or a deliberate reconciled model. Do not overlay incompatible schemas.
2. Produce a field-level contract for every table/RPC above and map it to that canonical schema.
3. Redesign payout UI and RPC contract for separate approver and settlement confirmer; add the equivalent distinct-actor rule to refund completion.
4. Align digital file storage and download flow with one reviewed entitlement model; decide refund/chargeback/suspension revocation behavior.
5. Add server-side file MIME/signature/size validation and explicit bucket restrictions.
6. Configure only the intended project's public URL and anon/publishable key after schema/RLS validation; never use a service-role key in browser code.
7. Use explicitly authorized controlled customer/seller/admin test accounts for end-to-end positive and negative tests.

**Status:** Source contract inventory completed and compared to known live schema state. No code or database change applied. Not a browser test or production readiness approval.
