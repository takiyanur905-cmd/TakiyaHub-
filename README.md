# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Repository implementation
- Responsive Bengali frontend: `index.html`.
- Supabase browser integration: `app.js`.
- Public-only configuration template: `config.js`.
- Core schema and RLS: `supabase/migrations/20261220000100_core_marketplace.sql`.
- RPC privilege hardening: `supabase/migrations/20261220000200_security_hardening.sql`.
- Staging verification checklist: `supabase/tests/staging_verification.sql`.
- First-admin one-time runbook template: `supabase/ops/bootstrap_first_admin.template.sql`.
- Static CI checks: `.github/workflows/quality.yml` and `scripts/check.js`.

## Implemented in code (not yet live-verified)
- Email/password signup, login, logout, and password-reset email request.
- Published product catalog.
- Authenticated seller applications and application status display.
- Approved sellers can submit product metadata for admin review and see their listing statuses.
- Admin can review pending seller applications and product listings through protected RPCs.
- Privileged admin UI and queued records are cleared when the session changes.
- RLS is enabled in the core migration.

The frontend requires the matching Supabase migration to be applied and `config.js` to contain the project's Supabase URL and public anon/publishable key. Never put a service-role key in browser code.

## Not yet implemented or verified
- Password recovery completion (setting a new password after following the recovery link).
- Secure first-admin bootstrap execution.
- Customer checkout and trusted order creation.
- Payment gateway, verified payment webhooks, refunds, seller payouts.
- Private digital-file storage and entitlement-checked downloads.
- Commission calculation and immutable balanced ledger-posting RPCs.
- Full automated database/security tests and deployed browser end-to-end tests.

The SQL migrations are committed to GitHub only; they have **not** been applied to Supabase in this work session. No live database credentials or connection were used. Frontend workflows have not been tested against a live database.

## Staging procedure
1. Review both migrations and take a backup before applying them.
2. Apply migration 001, then migration 002, to a non-production Supabase project.
3. Configure the frontend with the matching project URL and public anon/publishable key only.
4. Create separate customer, seller, and admin test accounts.
5. Follow `supabase/tests/staging_verification.sql`.
6. Bootstrap the first admin only by following the one-time SQL template after independently confirming the exact Auth UUID. Do not run it with the placeholder value.
7. Do not accept customer funds until checkout, webhook signature verification, reconciliation, refunds, payout controls, and independent security review pass.

## Release Gate
Do not call TakiyaHub 100% complete until:
- Migrations are applied and verified in Supabase.
- All RLS policies and SECURITY DEFINER functions receive independent review.
- Signup, login, password recovery, and customer/seller/admin permissions pass.
- Listing moderation and the complete customer order lifecycle pass end-to-end.
- Private file delivery is access-controlled and tested.
- Payment, refund, commission, payout, and ledger reconciliation pass.
- Deployed pages pass external-browser smoke tests.

## Run locally
Open `index.html` in a modern browser after setting `config.js`. Without valid Supabase configuration, the app intentionally displays a setup notice and does not pretend that real marketplace operations are available.
