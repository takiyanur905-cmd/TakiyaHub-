# Hosted Storage/Auth runtime test

This test uses real Supabase Auth user sessions and the Storage HTTP API. It is
separate from SQL/RLS fixture tests and must run only against a dedicated,
disposable Supabase staging project containing the reviewed Marketplace schema.

## Required GitHub Actions secrets

- `STAGING_SUPABASE_URL`
- `STAGING_SUPABASE_ANON_KEY`
- `STAGING_SUPABASE_SERVICE_ROLE_KEY`

The workflow is manual-only and requires the exact input
`DISPOSABLE-STAGING`. It refuses the canonical project reference
`sgtxegownblxckdxlmbs`. The service-role key is used only by the runner for
synthetic fixture setup and cleanup; it is never written to the repository or
used by the browser.

## Coverage

- Creates four synthetic Auth accounts (two sellers, two customers).
- Uses their password-grant JWTs for actual Storage API upload/download.
- Checks seller folder ownership, anonymous denial, seller-to-seller denial,
  unpaid-customer denial, paid-entitlement download, and cross-customer denial.
- Verifies the item-level entitlement RPC returns only the purchased product.
- Confirms a deactivated seller cannot read their previously uploaded object.
- Removes synthetic objects, rows, and Auth users in a cleanup block.

The script does not activate refunds, payouts, payment providers, or customer
transactions. Its `payment_records` row is a synthetic verified fixture in the
disposable test project only.

## Important limitation

This repository does not currently have a verified disposable hosted Supabase
project or its CI secrets. The canonical hosted project is not a test target.
Therefore this workflow is a prepared, guarded test harness; a successful run
against isolated hosted staging is still required before Hosted Storage Runtime
Verification can be marked passed.
