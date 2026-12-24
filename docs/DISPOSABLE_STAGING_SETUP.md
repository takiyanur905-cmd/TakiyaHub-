# Disposable Supabase staging preparation

This is a preparation checklist only. It does not create a Supabase project, apply
migrations, deploy an Edge Function, or change any existing hosted resource.

## Isolation requirements

1. Create a **new, disposable Supabase project** dedicated to TakiyaHub integration
   tests. Do not reuse the canonical TakiyaHub project, Takiya Win, or any customer
   environment.
2. Confirm the new project's reference is different from the canonical
   `sgtxegownblxckdxlmbs` reference. The hosted workflow independently rejects
   that canonical reference.
3. Use synthetic test accounts and synthetic marketplace rows only. Do not import
   production users, orders, payment records, seller files, or secrets.
4. Apply the reviewed schema to this disposable project only, using a separately
   approved staging setup procedure. Do not enable refund completion, payouts,
   payment-provider callbacks, or digital delivery.
5. Create the private `takiya-product-files` bucket and configure the reviewed
   RLS/storage policies before running the hosted test. Do not upload real customer
   content.

## GitHub Actions secrets

Configure these repository Actions secrets only after the disposable project is
ready:

- `STAGING_SUPABASE_URL`
- `STAGING_SUPABASE_ANON_KEY`
- `STAGING_SUPABASE_SERVICE_ROLE_KEY`

Never commit these values, paste them into an issue/PR, or expose the service-role
key to browser code. The workflow passes them only to the hosted test runner.

## Manual test procedure

1. Open the repository Actions tab and select
   **Hosted Storage Auth and isolation (disposable staging only)**.
2. Choose **Run workflow** and enter the exact confirmation
   `DISPOSABLE-STAGING`.
3. Review the target project URL and confirm it is the disposable project before
   starting. The workflow refuses the canonical project reference.
4. Review every test result and cleanup result. If cleanup is incomplete, stop and
   remove only the synthetic fixtures in the disposable project before another run.
5. Record the run URL and test summary in PR #97. A prepared workflow or successful
   PostgreSQL test is not a substitute for this hosted Auth/Storage run.

## Current status

- Workflow and test harness are committed in PR #97.
- No disposable hosted project has been provisioned or verified by this checklist.
- No staging secrets have been configured by this checklist.
- Hosted Auth/Storage verification remains **not run** until a successful manual
  Actions run against the isolated disposable project exists.
