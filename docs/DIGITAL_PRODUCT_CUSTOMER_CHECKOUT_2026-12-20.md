# Digital Product Customer Catalog and Checkout
Date: 2026-12-20

## Delivered on foundation/core-platform
- Added a customer-only Digital Products panel in the existing customer workspace.
- Panel calls `list_published_digital_products`, which exposes only product metadata (ID, title, description, price, seller ID, version, creation date). It never returns private Storage object paths.
- Catalog RPC returns only published products and returns no rows unless the `digital_products` feature is enabled.
- Added checkout button and `create_digital_product_order` RPC call.
- Checkout key is a UUID; database unique index on (customer_id, checkout_key) and RPC conflict handling make retries idempotent and reject key reuse for a different product.
- Server-side function reads current product price and seller from the published product row; clients cannot supply price or seller. It rejects unauthenticated and anonymous-auth sessions, self-purchases, unpublished products, zero-price products, and disabled feature.
- Order starts as `awaiting_payment`; no payment row, provider, or money movement is created. Payment remains disabled until a verified payment method is selected and configured.

## Staging verification
- Applied checkout schema and both RPCs to isolated Staging project `gfayftyjrbpxnajxtcve`.
- Read-back confirms both RPCs are SECURITY DEFINER with empty search_path, executable by authenticated and not executable by anon.
- Unique customer/checkout-key index exists.
- Negative SQL test confirms checkout rejects missing authentication.
- Digital Products feature remains disabled (0 enabled); no published products or Auth users exist. Therefore no successful signed-in checkout, order fixture, payment, or download lifecycle test was possible.

## Safety boundaries
- No Production schema or frontend changes.
- No payment provider, billing, or payout service selected or activated.
- PR #1 remains Draft/unmerged pending the production migration/frontend cutover plan.
