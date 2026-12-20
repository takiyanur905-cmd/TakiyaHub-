# TakiyaHub Staging Migration Trial — 2026-12-20

## Environment
- Staging project: `TakiyaHub-Staging`
- Project ref: `gfayftyjrbpxnajxtcve`
- Region: `eu-west-1`
- Project status verified: `ACTIVE_HEALTHY`
- The production `TakiyaHub` project was not modified.
- The legacy `takiya-win` project was paused with the user's approval to free the second free-project slot. It was not deleted.

## Applied to staging
The following PR #1 foundation migrations were trialed in staging:
1. `0001_core_platform.sql` — applied as `core_platform`.
2. `0002_feature_domains.sql` — original source failed due to malformed PL/pgSQL dollar-quote delimiters. A staging-only patched copy was applied as `feature_domains_staging_hardened`; the SECURITY DEFINER helper's search_path was changed from `public` to empty.
3. `0003_current_user_roles.sql` — staging-only copy applied as `current_user_roles_staging_hardened`; SECURITY DEFINER search_path changed to empty.
4. `0004_financial_workflows.sql` — staging-only copy applied as `financial_workflows_staging_hardened`; six SECURITY DEFINER functions had search_path changed from `public` to empty.
5. `0005_rls_hardening.sql` — applied as `rls_hardening`.

The original GitHub branch files were not changed by these staging patches.

## Verification
- PostgreSQL 17.12.
- 40 public tables found.
- 40/40 public tables have RLS enabled.
- Security Advisor reported 4 RLS-enabled tables with no policies (`journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`). These are currently deny-by-default; confirm intended privileged access before changing.
- Security Advisor reported 8 authenticated-executable SECURITY DEFINER functions. These include role-introspection and financial/admin RPCs; their internal role checks and grants require further review and JWT tests. Do not broadly revoke without checking app dependencies.
- No Auth users or JWT role-isolation tests have been created/run in this staging trial.
- No live payment provider, webhook, seller payout, or real-money transfer was activated.

## Blockers
- `0002_feature_domains.sql` in the PR branch contains malformed DO-block dollar quoting and an unsafe `search_path = public` on `has_any_role`; staging-only corrections were needed.
- `0003_current_user_roles.sql` and `0004_financial_workflows.sql` also used `search_path = public` on SECURITY DEFINER functions; staging-only copies use an empty search_path.
- `0006_admin_delivery_ledger.sql` failed preflight because its DO-block delimiter check did not pass. It was not applied.
- Migrations `0007`–`0019` have not been applied.
- PR #1 remains draft/unmerged. Its schema is not yet compatible with production main, and staging trial does not authorize merging or production deployment.

## Next release gates
1. Repair and review `0006` before attempting it.
2. Review all remaining SECURITY DEFINER functions for empty search_path and fully schema-qualified references.
3. Apply remaining migrations sequentially in staging only, with a rollback/recovery plan.
4. Run JWT tests for anonymous/customer/seller/admin roles, RLS isolation, payout/refund authorization, idempotency and concurrency.
5. Only after those gates pass, plan a separate production-compatible vertical slice and browser/API integration.
