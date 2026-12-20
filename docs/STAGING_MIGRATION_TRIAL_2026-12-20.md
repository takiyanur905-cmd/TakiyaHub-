# TakiyaHub Staging Migration Trial — 2026-12-20

## Environment
- Staging project: `TakiyaHub-Staging`
- Project ref: `gfayftyjrbpxnajxtcve`
- Region: `eu-west-1`
- Project status verified: `ACTIVE_HEALTHY`
- Production `TakiyaHub` was not modified.
- Legacy `takiya-win` was paused with the user's approval to free the second free-project slot. It was not deleted.

## Migration trial
All 19 PR #1 migrations (0001–0019) were applied successfully to this isolated staging project. Several staging-only corrections were necessary:
- `0002_feature_domains.sql`: fixed malformed DO-block dollar quoting; changed SECURITY DEFINER helper search_path from `public` to empty.
- `0003_current_user_roles.sql`: changed SECURITY DEFINER search_path to empty.
- `0004_financial_workflows.sql`: changed all six SECURITY DEFINER function search_paths to empty.
- `0006_admin_delivery_ledger.sql`: fixed three malformed function-body dollar delimiters and changed SECURITY DEFINER search_paths to empty.
- `0007`–`0019`: changed SECURITY DEFINER function search_paths from `public` to empty before applying.
- Original GitHub branch migration files were not modified by these staging patches.

## Post-migration catalog verification
- 44 public tables found.
- 44/44 public tables have RLS enabled; 0 RLS-disabled public tables.
- RLS policies exist for 40 tables. Four tables intentionally currently have no policies: `journal_entries`, `journal_lines`, `ledger_accounts`, and `user_roles`. With RLS enabled and no policies, API roles are denied by default. Confirm intended privileged access before adding policies.
- SECURITY DEFINER functions were reviewed for search_path. One inherited function, `post_journal_entry(text,text,uuid,text,jsonb)`, was separately changed to an empty search_path and its ACL confirmed as postgres/service_role only.
- Two trigger-only affiliate commission functions had EXECUTE revoked from PUBLIC, anon and authenticated; catalog checks confirmed anon/authenticated cannot invoke them directly.
- Security Advisor now reports no anon-executable SECURITY DEFINER warnings. It reports 31 authenticated-executable SECURITY DEFINER warnings, including intended role-guarded admin/customer/seller RPCs. These require role/JWT authorization tests, not blanket revocation.
- Security Advisor's four no-policy RLS findings are the ledger and role tables above; do not add broad read/write policies just to silence the informational lint.

## Not yet verified
- No Auth test users were created; anonymous/customer/seller/admin JWT isolation tests remain pending.
- No actual concurrent payout/refund/order tests have been run.
- No payment provider, signed webhook, live seller payout or real-money payment has been activated.
- The migrations' successful application proves SQL parsed and applied in staging; it does not prove all business logic or authorization paths are correct.
- PR #1 remains draft/unmerged and is still incompatible with production main's schema/frontend. Do not merge or deploy this branch to production based only on the staging trial.

## Next release gates
1. Review the 31 authenticated SECURITY DEFINER RPCs individually for role checks, grants, search_path and ownership isolation.
2. Create controlled staging customer/seller/admin test identities and run JWT/RLS tests.
3. Test order/refund/payout idempotency and concurrency, including negative/unauthorized cases.
4. Verify API/frontend integration against the staging schema and run browser smoke tests.
5. Only then design a production-compatible vertical-slice migration; no production migration is authorized by this trial.

## Additional SECURITY DEFINER review
- Catalog review found 37 SECURITY DEFINER functions in the staging schema.
- All 37 now have an explicit function-level search_path setting; no remaining function was found without a search_path setting.
- `post_journal_entry(text,text,uuid,text,jsonb)` is restricted to `postgres` and `service_role`; it is not executable by anon/authenticated.
- Two trigger-only functions (`adjust_affiliate_commission_after_refund()` and `create_affiliate_commission_after_payment()`) now have EXECUTE revoked from PUBLIC, anon and authenticated. Explicit privilege checks returned false for both anon and authenticated.
- After that correction, Security Advisor shows zero anon-executable SECURITY DEFINER findings and 31 authenticated-executable SECURITY DEFINER findings. Those 31 are not automatically vulnerabilities; they include intended authenticated RPCs and admin functions with in-function role checks. Each still needs negative JWT tests.
- Four informational RLS/no-policy findings remain for ledger tables and `user_roles`; these remain deny-by-default for API roles.
