# TakiyaHub

TakiyaHub is a Bengali-first marketplace for lawful digital products and services.

## Live website

- Public website: https://takiyanur905-cmd.github.io/TakiyaHub-/
- Hosting: GitHub Pages, deployed from `main`.
- Canonical Supabase project: `sgtxegownblxckdxlmbs` (Postgres 17, ap-southeast-1).
- Live database migration history: 41 records were verified read-only in canonical Supabase on 2026-12-28. Repository filename/version reconciliation is still open; this count is not authorization to replay or push migrations.
- Latest verified GitHub Pages deployment commit on `main`: `5dcffe02f6ec4f32805fdef742b1516dc3f1280d` (deployment workflow succeeded on 2026-12-28).

## Live migration-history reconciliation (read-only, 2026-12-28)

Supabase currently records 41 migration versions for canonical project `sgtxegownblxckdxlmbs`. The repository's `main` branch contains 42 SQL migration files and the current release candidate contains 45. Five live version/name pairs do not exactly match current repository filenames; additionally, `20261225170000_atomic_portpos_ipn_finalization.sql` is present in the repository but has no matching applied version in the live history. The candidate adds three further migrations that are not recorded as applied. These differences require a reviewed version/name and SQL-content equivalence map before any future migration push. Do not rename, repair, replay, or apply migrations to Live as part of this reconciliation.

## Repository implementation

- Responsive Bengali frontend: `index.html`; Supabase browser integration: `app.js`; public-only configuration: `config.js`.
- Active Marketplace migrations are in `supabase/migrations/`. Historical game/demo-wallet migrations are preserved under `supabase/legacy_migrations/` and are not part of the active Marketplace chain.
- Migrations 001–021 provide core schema, RLS, checkout/order workflows, private delivery metadata, ledger/Seller NET accounting, seller applications and moderation, payout maker-checker controls, account lifecycle, least-privilege client table grants, backend-only RPC execution boundaries, and owner-only defaults for future public functions.
- The final three migration filenames use the exact versions recorded by the canonical Live Supabase migration history. Do not rename them independently.
- First-admin runbook: `supabase/ops/bootstrap_first_admin.template.sql`.
- Reconciliation diagnostics: `supabase/ops/reconciliation_diagnostics.sql` (read-only).
- SQL verification and release assertions: `supabase/tests/`; CI definitions: `.github/workflows/` and `scripts/`.

## Implemented in code

- Public email/password customer signup; new profiles default to active `customer`. Seller privileges require separate Admin approval; Admin cannot be assigned through public signup.
- Profile self-service updates are restricted to approved fields; role and activation state are not client-updatable.
- Published product catalog with Bengali search, category filtering, sorting, pagination, product details, and a session-persisted multi-item cart.
- Customer profile, itemized order history, unpaid-order cancellation, seller application status, and guarded refund-request UI.
- Seller workspace for application evidence, service listing submission/editing, own order/payable/payout views.
- Admin workspace for seller evidence review, product moderation, order status/audit, account lifecycle, payout review, and guarded refund controls.
- Public Help Centre explains customer checkout, seller approval, refund review, payout boundaries, and disabled digital-file transfer.

## Approved accounting and refund boundaries

- Initial Marketplace commission is 0%; Seller NET is a seller payable, not Marketplace income.
- Multi-seller Seller NET is allocated proportionally to gross line sales, with leftover minor units distributed deterministically using Largest Remainder.
- Partial refunds reverse Seller NET cumulatively and proportionally. Any resulting negative Seller Payable is recovered from future Seller NET before further payouts.
- Refund requests apply to individual order items. Settled refund revokes entitlement only for the refunded item; other products in the same order retain access.

## CI and deployment evidence

- PR #68 merged to `main`: https://github.com/takiyanur905-cmd/TakiyaHub-/pull/68
- Exact merge SHA CI run #2363 passed all 7 jobs: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51162439328
- GitHub Pages deployment run #7 succeeded: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51162439432
- Release details: `docs/LIVE_RELEASE_CHECKPOINT_2026-12-23.md`.

## Not yet released for real transactions

The website is deployed and the canonical Marketplace schema is present, but do not advertise payment readiness or accept real customer funds yet.

- No payment provider or webhook signature verification is connected.
- Payment confirmation, refund completion, seller payout transfer, and digital-file transfer remain fail-closed.
- Live hosted Auth/email/JWT and full desktop/mobile end-to-end journeys still require controlled synthetic-account tests.
- Full off-site backup/restore evidence and independent external security/accounting review remain outstanding.
- Supabase Security Advisor read-only snapshot (2026-12-28): 17 authenticated-callable SECURITY DEFINER functions and leaked-password protection disabled; no critical-severity findings were returned. Catalog inspection confirmed all 17 authenticated entry points have an empty `search_path`, no `anon` EXECUTE, and no `service_role` EXECUTE. This is not independent security signoff; three functions added beyond the earlier 14-function review still need explicit source/call-chain review. Do not blanket-revoke authenticated EXECUTE.

## Operational safety

- Never put a service-role key, database password, SMTP password, payment secret, or webhook secret in browser code or GitHub.
- Do not reset, drop, or recreate the canonical primary database.
- Use `supabase/ops/release_runbook.md` for future production changes.
- Do not enable real-money flows, connect a provider, transfer funds, or turn on digital delivery without the relevant additional release gates.
