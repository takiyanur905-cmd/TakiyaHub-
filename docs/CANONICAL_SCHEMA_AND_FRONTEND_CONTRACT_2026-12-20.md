# TakiyaHub canonical schema decision and frontend contract — 2026-12-20

## Decision status
**Recommended target: the current `main` branch marketplace schema (migrations 001–009) as the canonical application contract. This is an engineering recommendation, not an applied database change or production approval.**

Why this is the least disruptive option:
- The current `index.html` and `app.js` use the same table names, field names, amount units, and RPC argument names defined by the main-branch migrations 001–009.
- The current primary Supabase project is a legacy/game schema and does not contain those marketplace tables.
- The connected TakiyaHub-Staging project contains a different marketplace generation (role model, product table, payout table, accounting tables and amount naming differ). It cannot be treated as a compatible target for this frontend without a planned migration/adapter.

## Canonical frontend-to-SQL contract (main branch)

| Frontend feature | Main-branch contract |
|---|---|
| Account/profile | `profiles(id, display_name, role, is_active)`; role enum customer/seller/admin |
| Seller application | `seller_applications`; `apply_as_seller(p_legal_name,p_shop_name,p_description,p_contact_phone)`; `review_seller_application(p_application_id,p_approve,p_note)` |
| Product catalogue | `products(id,title,summary,category,price_minor,currency,delivery_type,status)`; public rows are published only |
| Product moderation | `review_product_listing(p_product_id,p_approve,p_note)` |
| Private digital file | `product_files`; private Storage bucket `takiya-product-files`; product folder ownership enforced by policies |
| Customer order | `create_order(p_items jsonb)`; `cancel_unpaid_order(p_order_id)`; amount unit is minor BDT (poisha) |
| Customer file entitlement | `get_entitled_product_file(p_product_id)`; short-lived signed URL after paid-order entitlement |
| Seller order view | `get_seller_order_items()` |
| Seller accrued payable | `get_seller_payable_summary()`; returns accounting liability, not a bank balance |
| Seller payout request | `seller_payout_requests`; `request_seller_payout(p_amount_minor,p_seller_note)`; `cancel_seller_payout_request(p_request_id)` |
| Admin payout review | `admin_review_seller_payout(p_request_id,p_action,p_admin_note,p_transfer_reference)`; external transfer must already be independently confirmed before mark-paid |
| Admin order fulfilment | `admin_advance_order(p_order_id,p_next_status,p_note)`; only verified paid orders may progress |
| Payment posting | `record_verified_order_payment(...)`; service-role only, called only by a trusted webhook backend after signature/reference/amount/currency/idempotency checks |

## Migration sequence in the repository
1. `20261220000100_core_marketplace.sql`
2. `20261220000200_security_hardening.sql`
3. `20261220000300_orders_delivery_ledger.sql`
4. `20261220000400_admin_order_operations.sql`
5. `20261220000500_seller_order_view.sql`
6. `20261220000600_admin_bootstrap_guard.sql`
7. `20261220000700_storage_object_approval_guard.sql`
8. `20261220000800_seller_payable_summary.sql`
9. `20261220000900_seller_payout_requests.sql`

The above sequence is repository source, not evidence that these migrations are applied to either connected Supabase project.

## Important boundaries and open decisions
- The frontend `config.js` currently has empty Supabase URL and public anon/publishable key. Do not commit secret keys; never expose service_role in browser code.
- Main-branch migration 009 records an externally verified seller settlement; it does not send money and does not verify ownership of a seller's payout destination.
- Main-branch migration 003 deliberately leaves payment posting to a trusted service-role backend. No provider, webhook backend, commission rate, or refund execution has been approved/implemented.
- The frontend contains the core digital marketplace workflow. The 18-feature staging catalog (advertising, affiliate, sponsored promotion, service marketplace and other future revenue streams) is not equivalent to 18 completed/active features. Its current enabled flags are all false.
- Staging currently uses a different schema generation: `user_roles`, `seller_profiles`, `digital_products`, `payouts`, `journal_entries`, `journal_lines`, and paisa-based field names. Do not run main migrations over it or point the current frontend at it without a separately reviewed conversion plan.
- Primary Supabase remains a legacy/game schema. Do not apply marketplace migrations to it without explicit project confirmation, backup, baseline review and rollback plan.

## Safe next steps
1. Keep the main-branch migration set as the proposed canonical schema contract.
2. Build a fresh, isolated validation environment that exactly matches migrations 001–009; do not repurpose or overwrite the current staging project in this audit.
3. Verify every migration and SQL function in order, then create controlled customer, seller and admin test identities through a secure approved process.
4. Run authenticated RLS/RPC, storage upload/download, order lifecycle, payout accounting and negative privilege tests.
5. Update the frontend only where tests reveal a contract mismatch; then run browser lifecycle tests.
6. Only after passing the release gate should production migration, configuration, payment, and payout activation be considered.

## Actions not performed
No migrations applied; no database writes; no project reset; no frontend code change; no key copied into Git; no payment or payout enabled; no money transferred; no paid service purchased; no new external authorization requested.
