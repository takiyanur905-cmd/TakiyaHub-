# Live RPC/table presence matrix — 2026-12-20

Read-only catalog comparison of the exact frontend contract in `app.js` against:
- Primary project: `botosranvfrifjfudbtc`
- Staging project: `gfayftyjrbpxnajxtcve`

No database changes were made.

## Frontend RPC presence

| Frontend RPC | Primary | Staging |
|---|---:|---:|
| `get_seller_payable_summary` | Missing | Missing |
| `get_seller_order_items` | Missing | Missing |
| `get_entitled_product_file` | Missing | Missing |
| `create_order` | Missing | Missing |
| `apply_as_seller` | Missing | Missing |
| `request_seller_payout` | Missing | Present, but staging signature/model differs |
| `cancel_seller_payout_request` | Missing | Missing |
| `admin_review_seller_payout` | Missing | Missing |
| `cancel_unpaid_order` | Missing | Missing |
| `admin_advance_order` | Missing | Missing |
| `review_seller_application` | Missing | Missing |
| `review_product_listing` | Missing | Missing |

## Frontend table presence

| Frontend table | Primary | Staging |
|---|---:|---:|
| `profiles` | Present | Present |
| `seller_applications` | Missing | Missing |
| `products` | Missing | Missing |
| `product_files` | Missing | Missing |
| `orders` | Missing | Present, but staging schema is not the frontend contract |
| `order_items` | Missing | Missing |
| `order_status_events` | Missing | Missing |
| `seller_payout_requests` | Missing | Missing |

## Conclusion

Neither connected project currently satisfies the frontend's declared database contract.

Staging has a different marketplace/finance model. Its `request_seller_payout` is a paisa-based function with arguments `p_amount_paisa, p_method, p_destination_masked, p_idempotency_key`, not the frontend's `p_amount_minor, p_seller_note`. The staging payout table is `payouts`, not `seller_payout_requests`.

The primary project is the legacy game/wallet/referral schema and lacks the marketplace tables and all 12 frontend RPC names checked here.

**Release consequence:** do not populate `config.js` with either project's URL/key yet. First approve one canonical schema and reconcile migrations, RPC signatures, table fields, storage bucket, and RLS. This matrix is a catalog-presence check only; it does not validate table columns, policies, grants, or runtime behavior.
