# TakiyaHub Admin RPC Negative Check — 2026-12-20

- Environment: isolated Staging project `gfayftyjrbpxnajxtcve` only.
- Executed a rolled-back SQL transaction with PostgreSQL role set to `authenticated` and a non-existent test subject UUID in the request JWT claim setting.
- `public.admin_list_users()` rejected the caller with the expected `administrator required` guard.
- `public.admin_list_seller_applications()` rejected the caller with the expected `seller administrator required` guard.
- The test transaction was rolled back; no rows or roles were created or changed.
- This is a simulated Postgres role/claim negative check, not a signed JWT or HTTP Data API test. It does not replace customer/seller/admin JWT testing.
- Production was not accessed or changed. No test user, credential, paid service, or external access grant was created.
