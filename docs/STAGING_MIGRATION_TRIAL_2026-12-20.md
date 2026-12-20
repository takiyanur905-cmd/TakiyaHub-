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


## Targeted customer/seller/admin RPC source review — 2026-12-20
Reviewed the deployed staging definitions (read-only catalog inspection) for the following self-service and privileged functions:
- Customer/affiliate: `affiliate_commission_statement()`, `attribute_affiliate_order(uuid,text)`, `create_affiliate_click(uuid,text)`, `claim_digital_product_download(uuid)`, `request_refund(uuid,bigint,text,text)`, `request_campaign_checkout(text,uuid,text)`, `submit_campaign_payment_evidence(uuid,text,text)`.
- Seller: `seller_commission_statement()`, `request_seller_payout(bigint,text,text,text)`, `seller_deliver_digital_product(uuid,uuid,text,text)`, `submit_seller_application(text)`.
- Admin: `admin_complete_refund(uuid,text,text,text)`, `admin_set_user_role(uuid,text,boolean)`.

### Positive source-level controls observed
- Each reviewed function rejects a missing `auth.uid()`; seller statement additionally requires the seller role.
- Customer refund request verifies payment ownership and approved payment status, checks remaining captured amount, uses a payment row lock, and has an idempotency-key lock plus unique index.
- Seller payout requires an approved seller profile, locks that seller profile row (serializing separate payout requests), subtracts commission adjustments and already reserved/paid payouts, and enforces idempotency with a unique key.
- Affiliate attribution verifies the authenticated customer owns an eligible order; the unique partial index on `affiliate_clicks(converted_order_id)` prevents two clicks being attributed to the same order even under a race.
- Digital delivery checks seller ownership of the order and published product, checks product/order metadata match, and has a unique `(order_id, product_id)` index.
- Campaign checkout checks campaign ownership, locks the campaign row, validates campaign type/state/amount and uses a request key lock.
- Admin refund completion requires `is_finance_admin()`, locks refund/payment/order records and uses journal idempotency keys. Role assignment requires `super_admin` and writes an audit log.
- The inspected SECURITY DEFINER functions retain an explicit empty search_path.

### Follow-up findings / limitations
- `seller_deliver_digital_product` accepts an `p_idempotency_key` but does not use it as a database uniqueness/idempotency guard; practical duplicate delivery is currently prevented by the unique order/product constraint. Clarify whether the unused key should be removed or persisted/enforced in a future migration.
- `seller_deliver_digital_product` accepts a storage object path from the seller. Storage bucket policies and signed-download delivery were not validated in this source review; ensure object ownership/bucket path restrictions before enabling downloads.
- `claim_digital_product_download` increments the download count and returns a storage path; it does not itself mint a signed URL. The application must perform a separately authorized signed-URL step, and that path must be verified.
- Source inspection is not a substitute for executing calls as real customer/seller/admin JWTs. No users exist in staging, so no cross-user negative tests, role-escalation tests, or runtime storage checks were run.
- No database changes were made during this review. Production remains untouched.

### Current gate status
Source review of the selected high-impact RPCs: completed, with the follow-ups above.
Remaining: full 31-function authorization matrix, real staging JWT tests, Storage policy/signed URL validation, concurrent integration tests, and frontend/API browser smoke tests. PR #1 remains draft and is not approved for production deployment.


## Storage delivery access review — 2026-12-20
- Staging has one bucket: `digital-deliveries`, configured private (not public), with a 100 MiB object-size limit.
- The catalog query returned no Storage RLS policies in the `storage` schema. This is fail-closed for client-side object access, but it also means a customer cannot directly download through Storage until a narrowly scoped policy or trusted server-side signed-URL flow is implemented and tested.
- Do not make this bucket public. Before release, choose and test a least-privilege flow: seller upload restricted to the seller's own authorized object prefix, customer download restricted to an unexpired `digital_product_deliveries` row for that customer, and signed URLs generated only after the database authorization check. Avoid trusting a client-supplied object path alone.
- No Storage policy or bucket setting was changed. This is a staging-only finding; Production remains untouched.


## Storage review correction and staging hardening — 2026-12-20 (supersedes prior Storage section)

A follow-up direct catalog inspection corrected the earlier Storage-policy finding above. The prior statement that there were no Storage policies was inaccurate.

### Verified current Storage state
- `storage.objects` and `storage.buckets` both have RLS enabled.
- `digital-deliveries` is private (`public = false`), has a 100 MiB file-size limit, no MIME allowlist, and currently contains zero objects.
- `storage.objects` has two policies for this bucket:
  - `digital_delivery_seller_upload` (`INSERT`, authenticated): requires the first folder component to equal `auth.uid()` and an approved `seller_profiles` row.
  - `digital_delivery_participant_download` (`SELECT`, authenticated): requires a matching `digital_product_deliveries.storage_object_path` and the caller to be that delivery's customer or seller.
- `digital_product_deliveries` currently contains zero rows. No real upload/download flow has been exercised.

### Staging-only function hardening applied
Migration `secure_digital_delivery_file_ownership` was successfully applied to Staging only. It replaces `public.seller_deliver_digital_product(uuid,uuid,text,text)` to:
- require the path's first folder component to match the authenticated seller UUID;
- require the referenced object to already exist in `storage.objects` under `digital-deliveries`;
- require `storage.objects.owner_id` to match the authenticated seller;
- preserve existing paid-order, seller/product ownership, published-product, product/order matching and unique order/product delivery checks;
- retain `SECURITY DEFINER` with an empty `search_path`.

The function definition was read back after migration and the new path/owner checks were confirmed. The two Storage policies and private bucket settings were also re-read and confirmed unchanged. No objects or test users were created.

### Remaining Storage release gates
- Real authenticated seller upload test, including rejection of another seller's prefix.
- Customer download test for own delivery, rejection for another customer's delivery, and expiry/download-limit behavior.
- Verify the application performs Storage download with the caller's JWT after `claim_digital_product_download`; that RPC returns a path and does not itself mint a signed URL.
- Decide and enforce an appropriate MIME-type allowlist before accepting arbitrary seller uploads.
- Test real Storage behavior with controlled staging identities; catalog inspection alone is not a runtime authorization test.

This correction supersedes the earlier “no Storage policies” statement. Production remains untouched; the function hardening exists only in Staging and has not been committed to the PR #1 migration branch.


## Storage direct-download bypass closure and RPC ACL matrix — 2026-12-20

### Storage policy finding and staging correction
- The earlier participant SELECT policy allowed a customer with a delivery row to read the object directly through Storage. That path could bypass `claim_digital_product_download`, so expiry and download-count checks in the RPC were not guaranteed to run.
- Staging-only migration `restrict_digital_delivery_storage_read_to_seller` replaced that SELECT policy with `digital_delivery_seller_read_own_deliveries`. It allows only the seller recorded on a delivery row to read their own delivered object. The seller upload policy remains restricted to the seller's UUID folder and approved seller profile.
- Re-read verification confirmed exactly these two policies: seller INSERT and seller SELECT. Customer direct Storage SELECT is no longer allowed.
- Customer downloads are intentionally not enabled yet. A trusted Edge Function/server flow must authenticate the customer, call/perform the download-limit and expiry claim, and issue a short-lived signed URL only after authorization. The bucket remains private.

### SECURITY DEFINER ACL catalog check
- Rechecked all public SECURITY DEFINER functions: no function was executable by `anon` in the catalog results.
- Trigger/internal functions and `post_journal_entry` remain non-executable by `authenticated`; intended API RPCs are executable by authenticated and enforce in-function checks.
- Catalog-level keyword screening shows 16 admin RPCs contain both auth.uid() and a role-guard helper. This is source screening only, not a substitute for JWT negative tests.
- Staging currently has zero Auth users; no real customer/seller/admin JWT test can be claimed.

### Remaining release gates
- Implement and test the trusted signed-download Edge Function (customer ownership, expiry, download count, short URL TTL, no client-controlled bucket/path).
- Add a considered MIME allowlist and verify maximum file size at upload.
- Run real JWT tests for admin role denial, cross-customer isolation, seller ownership and role escalation.
- No changes to Production. PR #1 remains Draft/unmerged; Staging-only changes are not yet in the migration branch.


## Financial workflow constraints and signed-download readiness — 2026-12-20

### Additional catalog/source checks
- Inspected the staging definitions for payout, refund, campaign checkout, seller delivery, role assignment, and commission statement RPCs. This remains source/catalog review; no JWT calls or payment actions were executed.
- Payout table constraints enforce positive amounts, a unique idempotency key, valid statuses, and require proof URI plus paid_at when status is paid. A separate check prevents reviewed_by from matching seller_id.
- Refund table constraints enforce positive amounts, a unique idempotency key, valid statuses, and prevent approved_by from matching requested_by.
- Digital delivery constraints enforce download_count between zero and download_limit, a limit from 1 to 100, positive product version, and unique (order_id, product_id). Orders are restricted to BDT and enumerated lifecycle statuses.
- admin_review_payout requires finance-admin authorization, prevents a seller from reviewing their own payout, and requires proof before marking a payout paid. This records an administrator-confirmed payment; it is not a payment-provider integration or automatic payout.
- admin_review_refund requires finance-admin authorization and prevents the requester from approving their own refund. admin_complete_refund separately requires finance-admin authorization and provider reference/proof/reason fields before recording completion.
- admin_set_user_role requires super_admin; its assignable-role allowlist excludes super_admin, and self-granting super_admin is explicitly rejected.
- seller_deliver_digital_product accepts an idempotency key but does not enforce that key itself; duplicate delivery is instead blocked by the unique order/product constraint. This remains a cleanup/design item, not a demonstrated exploit.

### Signed-download implementation decision
- Staging currently has zero deployed Edge Functions and zero Auth users. Therefore a live signed-download endpoint cannot be meaningfully exercised with real customer JWTs yet.
- Supabase's current Edge Function guidance supports validating the caller with auth.getUser(token), forwarding the caller's Authorization header for user-context RPC calls, and using a server-only secret key for Storage signing. The function must keep platform JWT verification enabled.
- Do not deploy a placeholder or partially tested endpoint. The remaining implementation must accept only a delivery ID, validate the authenticated customer, call the existing atomic claim RPC, obtain the path only from that RPC, and create a short-lived signed URL using server-side credentials. A failure after claim must be considered so a transient signing error does not silently consume a download.
- No Edge Function was deployed, no secrets were added, no test users/objects were created, and no production project was modified.

### Gate update
- Source/catalog review expanded for the high-impact finance and role-management paths; key table constraints were confirmed.
- Still blocked on controlled staging Auth identities for JWT isolation and runtime Storage tests, plus a robust claim/sign failure strategy and frontend invocation integration. PR #1 remains Draft/unmerged.


## Expanded authenticated SECURITY DEFINER review — conflict-of-interest findings — 2026-12-20

### Catalog-wide ACL check
- Re-read all 37 public SECURITY DEFINER function definitions and catalog privileges in Staging.
- No function is executable by anon. The intended authenticated RPCs remain executable by authenticated and rely on internal authorization checks.
- All reviewed functions retain explicit function-level search_path configuration. This is a source/catalog check, not a live JWT authorization test.

### Positive admin controls confirmed in source
- Finance reconciliation RPCs require super_admin, finance_admin, or analyst.
- Payment, payout, refund review and refund completion require finance-admin authorization; payout review locks the payout row and requires proof before marking paid.
- Seller review requires super_admin or seller_admin; affiliate-program and paid-campaign reviews enforce their respective admin role sets and valid state transitions.
- Role assignment requires super_admin and the assignable-role list excludes super_admin.
- Listing moderation uses a fixed allowlist of table names and status decisions, parameterizes listing IDs/statuses, locks the target row, and writes an audit log.

### Follow-up security findings — not patched yet
1. admin_review_payment has no explicit maker-checker check against the order customer. The function locks the payment/order and checks finance-admin role and order state, but source does not reject v_order.customer_id = auth.uid(). A finance-admin account that is also the customer on that order could potentially approve its own payment evidence. Add a self-review denial and a real JWT negative test before release.
2. admin_review_seller does not explicitly reject p_seller_id = auth.uid(). A user who also holds seller_admin/super_admin could review their own seller profile. Add a self-review denial unless an independently approved exception policy is documented.
3. admin_moderate_listing validates table names and decisions but does not compare the listing owner field with auth.uid(). A content/seller admin who owns a listing may be able to moderate their own listing. Add owner/self-review checks per supported table (owner columns differ) or document a strict separation-of-duties exception.
4. admin_list_users returns phone numbers and role assignments to support_admin, seller_admin, and super_admin. This is not an unauthenticated exposure, but it is broad personal-data visibility. Confirm support/seller operational need and narrow fields/roles if not necessary.
5. admin_list_seller_applications exposes applicant phone numbers to seller_admin/super_admin. Confirm this is required for seller verification and restrict access/log access if not.

### Status and safety
- These are source-level potential control gaps, not confirmed exploits; staging has zero Auth users, so no real JWT proof exists.
- No SQL changes were made in this review. No Edge Function deployed, no secrets/test users added, no payment actions executed, and Production remains untouched.
- Release remains blocked on resolving or formally accepting these separation-of-duties/privacy findings, then running positive and negative JWT tests.


## Staging-only administrator conflict-of-interest guards — 2026-12-20

Applied a staging-only migration named `add_admin_conflict_of_interest_guards` to `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`). It adds three explicit self-review denials:

- `admin_review_payment`: the finance reviewer cannot approve or reject payment evidence for an order where they are the customer (`orders.customer_id = auth.uid()`).
- `admin_review_seller`: a seller administrator cannot review their own seller profile.
- `admin_moderate_listing`: a moderator cannot publish/reject/suspend their own listing. The owner-column mapping is fixed per supported table (`seller_id`, `instructor_id`, `owner_id`, `employer_id`, `organizer_id`, `designer_id`); table names remain allowlisted and the row is locked before ownership is checked.

Read-back verification passed for all three guards. All three functions retain explicit safe `search_path` settings; `anon` does not have EXECUTE on any of them. This is a catalog/definition verification only: no Auth users exist in staging, so positive/negative JWT tests and real moderator workflows remain untested. Production and the open Draft PR #1 were not changed. The broader privacy questions about phone-number visibility in admin list RPCs remain open for a least-privilege review.


## Admin personal-data exposure and post-fix advisor check — 2026-12-20

Read back `admin_list_users` and `admin_list_seller_applications`. Both are `SECURITY DEFINER`, have explicit safe `search_path`, and are not executable by `anon`. However, both return profile phone numbers; `admin_list_users` additionally returns role arrays and is callable by `super_admin`, `support_admin`, and `seller_admin`, while seller applications are visible to `super_admin` and `seller_admin`. This is a least-privilege/privacy concern, not a demonstrated unauthorized-access exploit. No response columns or role grants were changed because the product's operational need for phone visibility and the intended support/seller-admin responsibilities have not yet been confirmed; removing fields blindly could break admin workflows.

Post-change Supabase Security Advisor check: zero anon-executable SECURITY DEFINER findings were returned in the prior full catalog audit; the current advisor still reports 31 authenticated-executable SECURITY DEFINER functions (role checks must be verified with real JWTs) and four RLS-enabled tables with no policies (`journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`). Those four remain deny-by-default for API roles; no broad policies were added. No Auth users exist in staging, so negative/positive role tests remain outstanding. Production remains untouched.


## Internal finance/authorization table direct-API privilege hardening — 2026-12-20

Catalog review found that four tables with RLS enabled but intentionally no policies (`journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`) still had broad direct table privileges granted to both `anon` and `authenticated` (SELECT/INSERT/UPDATE/DELETE and ancillary privileges). RLS with no policies already denied row access, but the grants were unnecessarily broad. Applied staging-only migration `revoke_direct_api_access_to_internal_finance_tables` to revoke all direct table privileges from `anon` and `authenticated` on these four internal tables.

Read-back verification: zero remaining direct table grants to `anon` or `authenticated` across all four tables; RLS remains enabled on all four. `post_journal_entry` remains non-executable by anon and authenticated, while the three admin reconciliation RPCs remain authenticated-executable (their internal role checks still require JWT runtime testing). No policies were added. Production and PR #1 remain unchanged. The four tables do not currently have FORCE ROW LEVEL SECURITY; table ownership and privileged function execution still need to be considered in any future database-role redesign.


## 2026-12-20 follow-up: default privileges and ledger trigger ACLs

- Staging-only migration `tighten_postgres_public_defaults` applied successfully.
- For objects created by the `postgres` role in schema `public`, future tables no longer receive default table privileges for `anon` or `authenticated`; future functions no longer receive default EXECUTE for `PUBLIC`, `anon`, or `authenticated`. New API exposure must therefore be granted deliberately.
- The corresponding default-privilege entries owned by `supabase_admin` were inspected but not changed: the migration executor lacked permission to alter that role's defaults. Current migrations execute as `postgres`; objects created under `supabase_admin` would need separate owner-level handling.
- Staging-only migration `revoke_direct_execution_of_ledger_triggers` revoked direct EXECUTE from `PUBLIC`, `anon`, and `authenticated` on `public.assert_journal_entry_balanced()` and `public.prevent_ledger_mutation()`. These are trigger functions attached to ledger integrity/immutability triggers; PostgreSQL invokes them through triggers without caller EXECUTE privilege.
- Read-back verified both functions now return `false` for anon/authenticated EXECUTE. All four associated ledger triggers remain enabled. `assert_journal_entry_balanced` has empty search_path; `prevent_ledger_mutation` still has `search_path=public` and is SECURITY INVOKER (not SECURITY DEFINER); source review is still needed before changing it.
- Security Advisor still reports 4 RLS-enabled/no-policy internal tables (intentional deny-by-default) and 31 authenticated-executable SECURITY DEFINER RPCs requiring role/JWT runtime validation. No Auth users exist in staging, so runtime JWT tests remain outstanding.
- A first attempt to change defaults for both `postgres` and `supabase_admin` was rejected for insufficient privileges and rolled back; no partial change from that attempt.
- Production remains unchanged. PR #1 remains unmerged. No payment, payout, user, or Storage data was created.


## 2026-12-20 follow-up: authenticated SECURITY DEFINER RPC source review

- Reviewed the source of all 31 SECURITY DEFINER functions currently executable by `authenticated`. This is a source/catalog review only; staging has zero Auth users, so no JWT runtime tests were possible.
- Admin and finance RPCs inspected consistently check `auth.uid()` and a role gate (via `has_any_role` or `is_finance_admin`) before privileged operations. The three previously added self-review guards remain present in payment, seller-review and listing-moderation workflows.
- User-facing RPCs inspected bind reads/writes to `auth.uid()`: affiliate commission statement, seller commission statement, current_user_roles, has_any_role, is_approved_seller, refund request, payout request, seller application, campaign checkout/evidence, affiliate click/attribution, seller digital delivery and download claim.
- `is_approved_seller(p_user_id)` explicitly requires the supplied UUID to equal `auth.uid()`; `has_any_role(p_roles)` only checks roles belonging to `auth.uid()`; `current_user_roles()` returns only the caller's own roles.
- `request_refund` locks the payment row, verifies the authenticated customer owns the order, requires approved payment, and caps cumulative non-rejected/non-failed refunds to the captured amount. `request_seller_payout` locks the seller profile row to serialize payout requests, requires approved seller status, subtracts adjustments and already reserved/paid payouts, and rejects excess requests.
- `attribute_affiliate_order` verifies authenticated customer ownership of an eligible order, prevents self-referral and duplicate attribution, and locks the click row. `seller_deliver_digital_product` checks seller-owned Storage path/object, paid seller order, published seller-owned product and product/order match.
- The digital download claim RPC increments a customer's download counter and returns a private object path; it does not mint a signed URL. Direct customer Storage SELECT remains blocked. A trusted signed-download Edge Function is still required, with careful handling so a signing failure does not consume a download. No Edge Function was deployed.
- Privacy concern remains: `admin_list_users` and `admin_list_seller_applications` expose phone numbers to their allowed admin roles. Role gates exist, but least-privilege necessity and masking policy still require a product-owner decision; no change made.
- Ledger trigger hardening: `prevent_ledger_mutation()` is a SECURITY INVOKER trigger function that only raises an exception. Its search_path was changed from `public` to empty. Read-back confirms both ledger trigger functions are non-definer, empty-search_path, not directly executable by anon/authenticated, and all four ledger triggers remain enabled.
- Current Security Advisor findings are not equivalent to confirmed vulnerabilities: 31 authenticated-executable SECURITY DEFINER functions are role-checked in source, but runtime JWT verification is still outstanding. Four no-policy internal tables remain intentionally deny-by-default.
- No production changes, no merge, no user/payment test data, and no paid services.


## 2026-12-20 follow-up: signed-download endpoint and admin phone minimization

### Staging-only changes
- Applied migration `secure_signed_download_finalize_and_admin_phone_scope` to Staging.
- `admin_list_users` now returns a phone number only to `super_admin` and `support_admin`; `seller_admin` still sees seller-applicant phone numbers through the separate seller-application workflow, but no longer receives phone numbers from the general user directory. Seller-admin phone-number search in the general directory is also disabled.
- The old customer-callable `claim_digital_product_download(uuid)` RPC has EXECUTE revoked from `PUBLIC`, `anon`, and `authenticated`, preventing direct count consumption/path disclosure.
- Added `finalize_digital_product_download(uuid,uuid)`, callable only by `service_role`. It atomically increments the download count only when delivery ownership, expiry, and remaining limit still match. This is called only after a signed URL has been created, so signing failure does not consume a download; if the final count update loses a race, the URL is not returned.
- Deployed Staging Edge Function `digital-product-download` (version 1, ACTIVE, platform JWT verification enabled). It accepts only a delivery ID, validates the bearer token with `auth.getUser`, looks up the delivery using the authenticated customer ID, checks expiry and count, creates a 60-second signed URL from the private `digital-deliveries` bucket using server-side credentials, then calls the service-role-only atomic finalizer. It never accepts a client-supplied bucket or object path.

### Verification and limits
- Read-back confirmed: the legacy claim RPC is not executable by anon/authenticated; the finalizer is not executable by anon/authenticated and is executable by service_role; both retain empty search_path. The Edge Function is ACTIVE with `verify_jwt=true`.
- Read-back confirmed the seller-only Storage SELECT policy remains present. Staging currently has zero Auth users, zero digital delivery rows, and zero objects in the delivery bucket. Therefore no live customer JWT, expiry, download-limit, race, or actual file-download test has yet been possible. Do not mark the download feature production-ready until those tests pass.
- The Admin privacy change is a least-privilege reduction, but its effect on the admin UI still needs role-specific integration checks.
- No secrets were manually added, no test users or files were created, no payment actions were taken, and Production was not modified. PR #1 remains Draft/unmerged.


## 2026-12-20 verification correction and CI status

- Rechecked the correct isolated Staging project (`gfayftyjrbpxnajxtcve`): Edge Function `digital-product-download` is present, ACTIVE at version 1, and has platform JWT verification enabled. An earlier cross-check was mistakenly run against the separate Production project (`botosranvfrifjfudbtc`), which is not the Staging database; the Production project has a different, legacy 9-table schema. That Production read did not indicate a Staging deployment failure.
- Read back the deployed Edge Function source. It validates the bearer token with `auth.getUser`, accepts only a UUID delivery ID, scopes the delivery lookup to the authenticated customer, checks expiry and current download count, creates a 60-second signed URL from the private `digital-deliveries` bucket, then calls the atomic service-role finalizer before returning the URL.
- Catalog privilege check confirms both `claim_digital_product_download` and `finalize_digital_product_download` are not executable by `anon` or `authenticated`; both have empty `search_path`. The finalizer is executable by `service_role` and updates the count atomically only if ownership, expiry and remaining limit still match.
- Current Staging counts: 44 public tables; 0 Auth users; 0 digital delivery rows; 0 objects in `digital-deliveries`. Therefore customer JWT, actual file delivery, expiry, limit and concurrency tests remain blocked until controlled test identities and data exist.
- GitHub Actions for PR #1 head `547052f38dc8c1e694b78492be36e64e258f9209` completed successfully: `frontend-build` (including API build/health smoke and API tests) and `schema-static-check` both passed. This is CI validation only, not a live Supabase/browser integration test.
- The repository default branch `main` still contains a legacy static frontend (`index.html`, `app.js`, blank public Supabase config) that does not match the PR #1 React/Vite schema. PR #1 remains Draft/open/unmerged and is not mergeable. Do not deploy or merge it until the Production migration and frontend cutover are separately planned and validated.
- Production was not modified. No Auth users, customer data, files, payment actions, new secrets, paid services or OAuth grants were created.

- Additional isolated SQL negative check: simulated the `authenticated` request role inside a rolled-back transaction and verified `finalize_digital_product_download` rejects it with `service role required`; the test made no data changes. This validates the function's internal role guard, but is not a real signed JWT test.
- Fresh RLS inventory: 44 public tables, 0 with RLS disabled.


## Customer digital-download UI integration — PR branch only

- Updated `src/main.tsx` on the existing Draft PR branch (`foundation/core-platform`, commit `ef75f9336b182a8caeb2ebb78b98ff2e39bd9a55`) to load only the signed-in customer's `digital_product_deliveries` rows under the existing customer-scoped RLS policy and display download usage/expiry.
- Added a customer action that calls `supabase.functions.invoke('digital-product-download', { body: { delivery_id } })`; the UI does not accept a bucket or object path and only opens an HTTPS signed URL returned by the Edge Function. Download count is updated locally after success; denied/expired/limit failures show a generic safe message.
- GitHub Actions run 328 is currently in progress at the time of this note. The schema-static-check step completed; frontend-build is queued. Do not treat this UI change as CI-passed until the workflow completes.
- This change is on the Draft PR branch only. It has not been merged, deployed, or connected to Production. Real Auth/browser/download tests remain blocked by zero Staging Auth users and zero delivery fixtures.


## Latest verification batch

- GitHub Actions run 328 for commit `ef75f9336b182a8caeb2ebb78b98ff2e39bd9a55` completed with overall `success`; both `schema-static-check` and `frontend-build` passed, including `npm run build` and API build/smoke test.
- Re-audited Staging `digital_product_deliveries` grants and found broad default table privileges remained despite RLS. Tightened Staging-only grants: revoked all privileges from `anon`; revoked all write/DDL-like table privileges from `authenticated`; retained only `SELECT` for `authenticated`. Read-back confirms the only remaining direct API grant is `authenticated SELECT`. RLS still scopes rows to the matching customer or seller. `service_role` privileges remain for trusted backend work.
- Reconfirmed Staging has 44/44 public tables with RLS enabled and the `digital-product-download` Edge Function is ACTIVE with JWT verification enabled.
- PR #1 remains Draft/open/unmerged and `mergeable=false`; latest frontend integration commit is on the PR branch only. No Production change or deployment was made.
- Runtime customer/seller/admin JWT and signed-file browser tests remain outstanding because Staging currently has no Auth users, delivery rows, or delivery objects. The CI pass does not replace those integration tests.

- Final privilege read-back after the grant change: `anon SELECT=false`; `authenticated SELECT=true`; `authenticated INSERT/UPDATE/DELETE=false`. `claim_digital_product_download` and `finalize_digital_product_download` are executable only by `service_role`, not by `anon` or `authenticated`; `seller_deliver_digital_product` remains authenticated-executable by design with seller/order/product ownership checks.
- Latest Supabase Security Advisor still reports the four internal ledger/role tables with no policies (intentional deny-by-default, API grants revoked) and 30 authenticated-executable SECURITY DEFINER functions. These 30 have already had source review and role/ownership gates documented; runtime JWT tests remain outstanding. The Advisor warnings are not being described as confirmed exploits.


## Follow-up Staging performance audit (2026-12-20)

- Rechecked project status: `TakiyaHub-Staging` is `ACTIVE_HEALTHY` on PostgreSQL 17.12.
- Rechecked counts: 44 public base tables, all 44 have RLS enabled; `auth.users` remains empty and the private `digital-deliveries` bucket contains zero objects.
- Rechecked `digital-product-download`: ACTIVE, version 1, JWT verification enabled.
- Supabase project issues currently report 72 RLS initialization-plan performance warnings, 30 authenticated-callable SECURITY DEFINER warnings, 2 multiple-permissive-policy warnings, 4 RLS-enabled/no-policy INFO findings (internal ledger/role tables), and 41 unindexed foreign keys before the latest index batch. These are lint/performance observations, not proof of exploitable access. No broad policy rewrite was made because each policy needs workload-aware review and real-user authorization tests.
- Added three targeted Staging-only indexes on `digital_product_deliveries(customer_id)`, `(seller_id)`, and `(product_id)` under migration `index_digital_delivery_participant_lookups`; all three definitions were read back successfully. A fresh performance scan now reports 38 unindexed foreign keys. The three new indexes are currently unused because Staging has no delivery rows or traffic; retain them for the known customer/seller/product lookup paths and reassess after realistic load tests.
- No Auth test-user administration/sign-in tool is available in the connected Supabase toolset, so no synthetic users or emails were created. Real JWT, RLS, seller upload, customer download, expiry/limit, and concurrent-download runtime tests remain outstanding.
- Production remains untouched; PR #1 remains Draft/unmerged. No paid services or external access grants were added.


## Foreign-key indexing batch (2026-12-20)

- Added 38 Staging-only B-tree indexes covering every remaining public-schema foreign key identified by the database audit, including affiliate, seller/listing, order/payment/refund, journal, newsletter, SaaS, and role-review relationships. Migration: `index_remaining_public_foreign_keys`.
- Post-change catalog verification reports `public_foreign_keys_without_leading_index = 0`; the latest Supabase performance scan no longer reports the `unindexed_foreign_keys` finding.
- The advisor now reports 56 unused indexes. This is expected in an empty, no-traffic Staging database and is not evidence that the new indexes are harmful. Do not remove indexes solely on this scan; reassess with representative query plans and workload after seed/JWT tests.
- The 72 RLS initialization-plan warnings remain. No mass policy rewrite was applied: policy expressions need exact review and regression tests before optimization.
- Staging only; Production untouched, PR #1 remains Draft/unmerged, no paid services or new access grants.


## RLS policy performance optimization (2026-12-20)

- Updated Staging public RLS policy expressions to wrap direct `auth.uid()` calls in scalar SELECTs, preserving the existing ownership and role conditions. This addresses per-row re-evaluation identified by Supabase's `auth_rls_initplan` linter.
- Consolidated the two duplicate-permissive SELECT policy pairs on `affiliate_clicks` and `affiliate_programs` into single equivalent OR expressions, preserving referrer, program-owner, active-program, and administrator visibility semantics.
- Post-change Supabase performance Advisor reports no performance warnings in the queried category; specifically the 72 `auth_rls_initplan` and 2 multiple-permissive-policy findings are cleared. Policy catalog read-back confirms the consolidated expressions.
- This is catalog/linter verification only, not proof of runtime authorization equivalence. Real JWT tests across customer, seller, and admin roles remain required before release.
- Staging only. Production remains unchanged; PR #1 remains Draft/unmerged; no paid services or access grants.


## Release-gate checkpoint (2026-12-20, continued)

### Verified in this batch
- Supabase Staging project `gfayftyjrbpxnajxtcve` is `ACTIVE_HEALTHY`.
- Security Advisor currently reports 30 authenticated-callable SECURITY DEFINER warnings. These are intentional API RPC candidates with source-reviewed role/ownership checks; the warning itself is not proof of a vulnerability. Four `rls_enabled_no_policy` INFO findings remain on internal finance/role tables, which have no API policies and had direct anon/authenticated grants revoked.
- The `digital-product-download` Edge Function is ACTIVE, version 1, with platform JWT verification enabled. Source review confirms bearer-token user validation, customer-scoped delivery lookup, expiry/download-limit checks, private-bucket 60-second signed URL, and atomic service-role finalization before returning the URL.
- Supabase connector currently exposes no Auth user creation/sign-in/session or function invocation action. No test users or credentials were created, and no signed-JWT runtime test was claimed.
- PR #1 remains OPEN, DRAFT, UNMERGED, and `mergeable=false` (head `ef75f9336b182a8caeb2ebb78b98ff2e39bd9a55`). Its own description still says server-side financial operations and review are outstanding. Production remains unchanged.

### Remaining release gates
1. Provide a controlled way to create/verify separate customer, seller, and admin test identities and run real JWT/RLS tests (without exposing credentials in chat).
2. Run authenticated browser smoke tests for sign-up/login/logout/password recovery/profile and core seller/customer flows.
3. Exercise digital-delivery upload, ownership checks, expiry, download-limit concurrency, and signed-download end-to-end against Staging.
4. Complete independent security review of privileged financial/admin RPCs and privacy scope for admin phone-number fields.
5. Resolve main-vs-PR schema/frontend divergence with a reviewed migration and frontend cutover plan; do not merge/deploy while mergeable=false.
6. Complete payment-provider/webhook and payout integration design only after provider capabilities and fees are verified; no paid service has been enabled.
7. Complete final Production backup, migration ordering, rollback, monitoring, and release verification plan.

No percentage-complete claim is made from static checks alone. These are material release gates; Staging-only work does not make Production ready.


## CI test-honesty hardening (2026-12-20)

- Reviewed `server/test/api.test.ts` and found seven credential-dependent checks that previously returned early when test tokens were absent; Vitest therefore counted them as passing rather than skipped.
- Updated PR #1 branch `foundation/core-platform` at commit `44cc5fee29ed9e276824cbd5a1b07efc00655880`: those seven checks now use explicit `it.skipIf(...)`, so missing customer/other-customer tokens appear as skipped rather than false passes.
- Strengthened `RELEASE_GATE=true` guard to require all three role-specific sessions: `TEST_USER_ACCESS_TOKEN`, `TEST_OTHER_USER_ACCESS_TOKEN`, and `TEST_FINANCE_ADMIN_ACCESS_TOKEN`.
- GitHub Actions run 329 (`50632825680`) was queued after the commit; its result has not yet been observed. No claim of CI pass.
- This is test-reporting integrity improvement only. It does not create credentials or execute authenticated tests. PR remains Draft/unmerged; Production untouched.
