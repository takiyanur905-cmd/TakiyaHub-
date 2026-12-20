# Digital Delivery and Payment Review Guards
Date: 2026-12-20

## Seller digital delivery
- Seller Orders panel now offers a delivery action only for digital-product orders whose status is paid or processing.
- The client reads the seller-owned product file path under RLS, then calls `seller_deliver_digital_product`.
- Staging function now verifies seller ownership of the Storage path/object, paid order ownership, order/product identity, published seller-owned product, exact match to `digital_products.file_object_path`, and exact product version captured in order metadata.
- Delivery is idempotent by the unique (order_id, product_id) delivery row; successful delivery marks the order fulfilled and records an audit log.
- The private customer download path remains the signed-download Edge Function; customer direct Storage SELECT remains blocked.

## Finance payment review
- Staging `admin_review_payment` now refuses approval unless the submitted evidence URI is non-empty and the submitted amount exactly equals the order total.
- Mismatched payments can still be rejected; the amount match is only required for approval.
- Finance role gate, own-order conflict guard, row locks, state checks and review audit history remain.
- Commission rows are created only when an explicit positive commission amount is already stored on the order; the current checkout uses zero because no commission policy has been approved.
- No generic digital-product payment submission UI or provider is configured. Campaign payment evidence is a separate existing flow and is not assumed to be the digital marketplace gateway.

## Verification limits
- Staging migrations 0021–0024 were reapplied idempotently and are recorded in Supabase migration history.
- Staging function definitions read back with SECURITY DEFINER and empty search_path; anon cannot execute privileged functions, authenticated execution is restricted by each function's internal identity/role/ownership checks.
- No Auth users, paid orders, published products or Storage test fixtures exist in Staging, so actual seller delivery and finance approval were not run with signed JWTs.
- No Production changes, payment provider activation, or external service spending.
