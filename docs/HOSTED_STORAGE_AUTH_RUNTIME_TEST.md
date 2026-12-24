# Hosted Storage/Auth runtime test

This test uses real Supabase Auth user sessions and the Storage HTTP API. It is
separate from SQL/RLS fixture tests and must run only against a dedicated,
disposable Supabase staging project containing the reviewed Marketplace schema.

## Required GitHub Actions secrets

- `STAGING_SUPABASE_URL` (must be `https://<project-ref>.supabase.co`)
- `STAGING_SUPABASE_PROJECT_REF` (the exact 20-character disposable staging project ref)
- `STAGING_SUPABASE_ANON_KEY`
- `STAGING_SUPABASE_SERVICE_ROLE_KEY`

The workflow is manual-only, requires the exact input `DISPOSABLE-STAGING` (an incorrect or missing value fails the workflow instead of silently skipping the test), and runs inside the protected GitHub Environment `disposable-supabase-staging` (configure required reviewers before adding secrets). It requires the URL hostname to exactly match the allowlisted project ref, rejects non-HTTPS/custom hosts and URL paths, and refuses the known canonical TakiyaHub and separate Takiya Win project refs. The runner repeats these checks itself, so local invocation cannot bypass the target guard. The service-role key is used only by the runner for
synthetic fixture setup and cleanup; it is never written to the repository or
used by the browser.

## Coverage

- Creates four synthetic Auth accounts (two sellers, two customers).
- Uses their password-grant JWTs for actual Storage API upload/download.
- Checks seller folder ownership, anonymous denial, seller-to-seller denial,
  unpaid-customer denial, paid-entitlement download, and cross-customer denial.
- Verifies the item-level entitlement RPC returns only the purchased product.
- Confirms a deactivated seller cannot read their previously uploaded object.
- Removes synthetic objects, rows, and Auth users in a cleanup block. Every cleanup operation is checked; any failed deletion is reported and makes the workflow fail rather than silently leaving fixtures behind.

The script does not activate refunds, payouts, payment providers, or customer
transactions. Its `payment_records` row is a synthetic verified fixture in the
disposable test project only.

## Important limitation

This repository does not currently have a verified disposable hosted Supabase
project or its CI secrets. The canonical hosted project and Takiya Win project are not test targets. A project ref stored in the protected staging allowlist is still an operator assertion; environment required-reviewer approval is therefore mandatory.
Therefore this workflow is a prepared, guarded test harness; a successful run
against isolated hosted staging is still required before Hosted Storage Runtime
Verification can be marked passed.
