# Admin RPC authorization and audit review — 2026-12-21

## Scope

Read-only source review of:
- `supabase/migrations/20261220000100_core_marketplace.sql`
- `supabase/migrations/20261220000200_security_hardening.sql`
- `supabase/migrations/20261220000400_admin_order_operations.sql`
- `supabase/migrations/20261220000700_storage_object_approval_guard.sql`
- `supabase/migrations/20261220000900_seller_payout_requests.sql`
- `supabase/migrations/20261220001000_seller_payout_maker_checker.sql`
- `supabase/tests/release_gate_assertions.sql`
- `supabase/tests/full_schema_payout_runtime.sql`

No live database was queried or changed in this review.

## Positive controls confirmed in source

1. `public.is_admin()` checks the authenticated profile ID, role `admin`, and `is_active=true`.
2. Seller application review, product listing review, and order advancement call `is_admin()` in their SECURITY DEFINER function bodies.
3. The reviewed migrations use an empty fixed `search_path` for these privileged functions and schema-qualify database objects.
4. `security_hardening` revokes default PUBLIC/anon execution for the review RPCs and grants authenticated execution; the functions still perform server-side admin checks.
5. Order advancement locks the order row and permits only `paid -> processing/completed` and `processing -> completed`. Its trigger writes an order-status event with actor and note.
6. Product approval requires an active seller and, for digital products, a real object in the designated private bucket under the product-specific path.
7. Payout approval and settlement are distinct in the active maker-checker migration; the same finance administrator cannot approve and mark paid. Settlement requires an external transfer reference and balanced seller-liability/clearing journal.
8. Release assertions inspect function privileges, fixed search paths, RLS policy presence, and the active maker-checker function contract.

## Coverage confirmed in current CI source

- Full-schema disposable PostgreSQL tests exercise payout maker-checker, seller RLS, rejection reasons, event immutability, payout journal, non-admin denial, and concurrent settlement.
- Release assertions inspect Admin RPC execute grants and admin-only order-status event visibility.
- Static checks cover Auth source contracts and digital Storage source contract.

## Remaining gaps / caveats

1. No real Supabase JWT integration test has been run against the selected canonical live schema. Disposable PostgreSQL fixtures are not a substitute for Supabase Auth/RLS runtime.
2. No complete Admin browser test covers an inactive admin session, customer attempting each Admin action, seller/product/order queue rendering, and error/refresh behavior.
3. The standalone `admin.html` remains a hardcoded demo prototype. Do not treat its buttons or metrics as operational.
4. The authenticated app has some real RPC-backed Admin queues, but user-management controls and a complete refund workflow are not implemented.
5. The Main payout maker-checker migration must not be presumed active on either live Supabase project. The tests apply it only to disposable schemas.
6. Admin role bootstrap must remain a trusted database/operator action. Never add a browser-facing role escalation endpoint or trust user-editable Auth metadata for authorization.

## Recommended next acceptance tests

Using disposable Supabase Auth identities only:
- anonymous, customer, seller, inactive admin, and active admin each attempt every privileged RPC;
- only active admin succeeds for the appropriate queue operation;
- invalid order transitions and unknown IDs fail without partial writes;
- every successful order status transition creates exactly one actor-attributed event;
- admin read policies expose only intended queue, payout, and ledger records;
- two different finance admins are required for payout approval and settlement;
- browser session refresh/logout immediately removes Admin UI access, with server-side RPC authorization still authoritative.

## Release status

**Not production-ready.** Source-level privileged RPC checks are present and the disposable PostgreSQL release suite passes, but live schema reconciliation, Supabase JWT runtime tests, and an operational Admin UI remain outstanding.
