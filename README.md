# TakiyaHub

TakiyaHub is a Bengali-first legal digital-products and services marketplace.

## Current implementation
- `index.html`: responsive static Bengali landing-page prototype.
- `supabase/migrations/20261220000100_core_marketplace.sql`: initial PostgreSQL/Supabase schema for profiles, seller applications, product listings, orders, and a ledger foundation.
- New accounts receive the `customer` role from an Auth trigger; clients cannot promote themselves to seller/admin.
- Seller applications are submitted through an authenticated RPC and require an admin review.
- Seller listings require admin moderation before they become publicly visible.
- Row Level Security is enabled on the marketplace tables.

## Important: not deployed or production-ready
The migration has been committed to GitHub only. It has **not** been applied to the Supabase project or tested against a live database in this work session. No Supabase credentials or project access were used.

The following are still not implemented:
- Real signup/login UI and password recovery
- Secure admin bootstrap and admin dashboard UI
- Seller application and listing-management UI
- Customer checkout and trusted order-creation flow
- Payment gateway integration, verified payment webhooks, refunds, seller payouts
- Secure private file storage and entitlement-checked digital downloads
- Commission calculation and immutable balanced ledger-posting RPCs
- Automated database, security, and browser end-to-end tests

## Migration notes
1. Review the SQL migration before applying it.
2. Apply it to a non-production Supabase project first.
3. Verify the Auth trigger, RLS behavior, seller application RPC, and admin moderation RPC with separate customer, seller, and admin test accounts.
4. Bootstrap the first admin only through a trusted, manual Supabase SQL Editor operation after confirming that account's Auth UUID. Never expose the service-role key in browser code.
5. Do not add real payment credentials or accept customer funds until checkout, webhook signature verification, reconciliation, refunds, and payout controls pass independent review.

## Release gate
Do not call this project 100% complete until:
- Migration is applied and verified in Supabase.
- RLS and all SECURITY DEFINER functions are independently reviewed.
- Signup/login/recovery and admin/seller/customer permissions pass tests.
- Listing approval and customer order lifecycle pass end-to-end tests.
- Private file delivery is access-controlled.
- Payment, refund, commission and ledger reconciliation tests pass.
- Deployed pages pass external-browser smoke tests.

## Run the current frontend
Open `index.html` in a modern browser. The current page is static and does not create real orders or accept payments.
