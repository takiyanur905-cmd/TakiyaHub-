# TakiyaHub live Marketplace schema and migration reconciliation

**Status: Marketplace schema is present in the canonical Supabase project. Migration 013 and the new Main-schema refund lifecycle remain branch-only. Do not apply either to Live without separate owner approval.**

## Canonical project identity

- Project: TakiyaHub
- Project ref: `botosranvfrifjfudbtc`
- Read-only inspection date: 2026-12-21
- Project is the canonical Marketplace database, not the older Staging project.
- Separate Staging project ref: `gfayftyjrbpxnajxtcve`; it contains a different/legacy schema generation and is not a source for Main migrations.

## Applied migration history

The live `supabase_migrations.schema_migrations` catalog contains the historical Takiya game/demo-wallet migrations, the explicit legacy-wallet removal, and Marketplace migrations 001–012, including:
- Core Marketplace foundation (001)
- Security hardening (002)
- Orders, private delivery and ledger foundation (003)
- Admin order operations (004)
- Seller order view (005)
- Admin bootstrap guard (006)
- Storage object approval guard (007)
- Seller payable summary (008)
- Seller payout requests (009)
- Payout maker-checker (010)
- Profile self-update column grants (011)
- Seller application legal documents (012)

Migration 013 (`20261221000100_seller_net_payable_accounting.sql`) is **not applied to Live**. The Main-schema refund lifecycle SQL is also a branch-only review draft under `supabase/ops/drafts/`, not a canonical migration.

## Fresh read-only live inventory

The canonical `public` schema currently has 14 Marketplace tables:
- `profiles`
- `seller_applications`
- `products`
- `orders`
- `order_items`
- `ledger_accounts`
- `ledger_transactions`
- `ledger_entries`
- `payment_records`
- `product_files`
- `order_status_events`
- `seller_payout_requests`
- `seller_payout_events`
- `seller_application_documents`

All 14 public tables have RLS enabled; the read-only catalog check found zero public tables without RLS.

Current live row counts:
- Auth users: 0
- Orders: 0
- Payment records: 0
- Ledger transactions: 0
- Ledger entries: 0
- Seller payout requests: 0
- Objects in the two Marketplace private buckets: 0

The live database therefore has no real customer/seller/admin identities or payment/order history available for authenticated end-to-end testing.

## Private Storage inventory

Both Marketplace buckets are private:
- `seller-application-documents`: 10 MiB limit; MIME allowlist is PDF, JPEG and PNG.
- `takiya-product-files`: 50 MiB limit; **MIME allowlist is currently NULL**.

Storage object RLS policies exist for seller-owned evidence, admin review, seller-owned product-file mutation, and buyer access through the entitlement helper. No actual objects exist to exercise ownership, signed URL expiry, MIME rejection, or download behavior. The product-file MIME allowlist and server-side content validation must be resolved before enabling digital uploads/downloads; the frontend currently keeps digital file transfers fail-closed.

## Security and performance observations

- Supabase Security Advisor reports 14 authenticated-callable SECURITY DEFINER functions. Source/ACL review documents the intended authorization checks; this advisory is not proof of a vulnerability and must not be "fixed" by blindly revoking RPC access used by the app.
- Earlier source/ACL inspection found no anon EXECUTE grant on the 14 reviewed Marketplace SECURITY DEFINER RPCs. Runtime adversarial JWT testing is still required.
- Supabase Performance Advisor reports 17 foreign keys without covering indexes. Review query patterns and add only justified indexes in a forward-only branch change; do not modify Live as part of this audit.

## Required next steps

1. Complete CI for the branch-only Main-schema refund draft and its integrated PostgreSQL tests.
2. Review and test the new refund functions for authorization, maker-checker separation, concurrency, balanced journals, idempotency, and future Seller NET debt recovery.
3. Obtain real customer, seller and admin test sessions only when an authorized test-account workflow is available; do not create users or send email without approval.
4. Test private Storage upload/download with synthetic objects, signed URL expiry, MIME allowlist, size limits, and cross-seller denial in a non-production environment.
5. Confirm a verified frontend deployment URL and run desktop/mobile browser acceptance tests. The repository's `config.js` contains the public Supabase URL and publishable key; no verified public TakiyaHub deployment URL has been established.
6. Select a payment/refund provider only after comparing fees, contracts, supported BDT methods, webhook signing, refunds, payout support, and costs. No provider is connected and no money movement is enabled.
7. Complete independent security/accounting review and present exact migration, backup/rollback plan, and impact before any Live release approval.

## Release boundary

- Do not apply migration 013 or the refund draft to Live.
- Do not enable payment, refund, payout or digital file transfer.
- Do not create real Auth users, send emails, connect providers, or incur paid costs without separate approval.
- Preserve the current Marketplace and historical migration records. No reset/drop/rewrite of Live data is authorized.
