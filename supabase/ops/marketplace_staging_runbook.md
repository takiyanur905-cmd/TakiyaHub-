# TakiyaHub marketplace staging runbook

## Purpose

Validate the reviewed marketplace migration set against a **separate, empty staging Supabase project**. The existing `TakiyaHub` project currently contains the game/demo-wallet schema and must not be repurposed by applying marketplace migrations on top of it. The legacy `takiya-win` project is reference-only.

## Current verified boundary

- Existing Supabase projects: `TakiyaHub` (`botosranvfrifjfudbtc`) and legacy `takiya-win` (`kqmntqjskwcoxkhcssat`).
- The current TakiyaHub project has game/demo-wallet tables and nine game-related migration records.
- Marketplace tables required by the frontend (including `seller_applications`, `products`, `orders`, `order_items`, `product_files`, and `seller_payout_requests`) were not present in the inspected live schema.
- No Edge Functions are currently deployed to the existing TakiyaHub project.
- `config.js` intentionally contains blank public Supabase settings. Do not point the marketplace frontend at the game/demo-wallet database.

## Before staging

1. Confirm the intended Supabase organization and staging project owner.
2. Obtain explicit approval for any non-zero project or infrastructure cost. Do not create a paid project without it.
3. Create or select a **separate empty staging project**. Do not use either existing project.
4. Confirm project status is healthy and record its project ref, region, and migration history.
5. Configure staging-only secrets in the deployment environment. Never commit service-role keys or database passwords.

## Migration application order

Apply only the nine reviewed marketplace migrations, in filename order:

1. `20261220000100_core_marketplace.sql`
2. `20261220000200_security_hardening.sql`
3. `20261220000300_orders_delivery_ledger.sql`
4. `20261220000400_admin_order_operations.sql`
5. `20261220000500_seller_order_view.sql`
6. `20261220000600_admin_bootstrap_guard.sql`
7. `20261220000700_storage_object_approval_guard.sql`
8. `20261220000800_seller_payable_summary.sql`
9. `20261220000900_seller_payout_requests.sql`

Do not apply files under `supabase/legacy_migrations/`. They are preserved for historical reference only.

## Required post-migration checks

- Verify all expected marketplace tables, indexes, constraints, triggers, functions, and storage bucket/policies exist.
- Verify RLS is enabled on every exposed table and inspect policies for anon, authenticated, and service-role access.
- Verify admin bootstrap is closed by default and that no ordinary user can self-assign admin or seller roles.
- Verify private product files cannot be listed or downloaded by unauthorized users; entitlement downloads must use short-lived signed URLs.
- Verify order creation is idempotent and totals are calculated server-side from approved product prices.
- Verify order status transitions, delivery entitlements, refunds, commission ledger postings, and seller payable calculations are atomic and auditable.
- Verify payout requests cannot exceed available payable balance, duplicate requests are blocked, and only authorized admin actions can approve/reject/mark paid with a transfer reference.
- Run tests with separate customer, seller, admin, and anonymous identities. Include negative authorization tests.
- Confirm no real payment gateway or automatic payout is enabled until signed webhook verification, reconciliation, refund handling, and provider review are complete.

## Frontend configuration gate

Only after staging migrations and RLS tests pass, set the staging project URL and public publishable/anon key in the staging deployment configuration. Never put a service-role key in browser code, `config.js`, or public repository files.

## Release decision

A successful static CI run is not a database or end-to-end release approval. Do not merge/deploy to production or claim release readiness until staging migration tests, authorization tests, browser smoke tests, and independent review of payment/payout flows pass.
