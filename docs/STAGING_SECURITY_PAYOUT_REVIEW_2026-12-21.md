# TakiyaHub Staging security and payout review

Date: 2026-12-21
Project: TakiyaHub-Staging (gfayftyjrbpxnajxtcve)
Method: read-only catalog, policy, trigger, function-definition and ACL inspection.

## Safety and test scope

No SQL writes, migrations, data edits, policy edits, function replacements, or Storage changes were performed. This is a static/read-only review of live database definitions, not a penetration test and not proof of correct behaviour under real user sessions.

GitHub Actions CI run #446 (50662334237), commit 3efcbdf0daced85f47117b02090ab939170185b0, completed successfully in all four jobs: static-checks, migration-release-gate, payout-maker-checker-postgres-test, and full-schema-postgres-release-gate. These jobs validate repository SQL in disposable PostgreSQL; they do not validate the different live Staging schema.

## Inventory observations

- Public schema inventory: 44 tables; all inspected tables reported RLS enabled.
- 18 feature-catalog rows were present. The inspected core profile, seller, order, payout and delivery tables reported zero rows in the table inventory. This is an observed inventory result only; it is not a claim about Auth users or Storage objects.
- Staging uses multiple roles in `user_roles` (including super_admin and finance_admin), rather than the single `profiles.role` enum used by the current main migrations.
- Staging has separate `payouts` and `payout_reviews`; it does not expose the current main payout request/event contract.

## Critical payout maker-checker finding

The live `public.admin_review_payout(uuid,text,text,text)` function is SECURITY DEFINER, owned by postgres, has an empty search_path, and is executable by authenticated and service_role. It checks that the caller is a finance admin and blocks a seller from reviewing their own payout. However, the inspected function does not compare the current reviewer with a separately stored approver identity. The `payouts` table has `reviewed_by` but no distinct `approved_by` and `paid_by` fields in the inspected column inventory. When marking a payout paid, the function updates `reviewed_by` to the current caller. Therefore, the live Staging function does not establish or prove that a different finance administrator completed settlement after approval.

Status: BLOCKER for real seller payout. Keep settlement disabled. Do not treat a `paid` status or `proof_uri` alone as evidence of maker-checker separation.

Required remediation before any live payout:
1. Add explicit approval actor/time and payer actor/time evidence, plus rejection actor/reason fields, using a reviewed forward-only migration.
2. Enforce `approved_by <> paid_by` in the database, not only in the UI.
3. Make each transition atomic and append-only in a payout event/audit table; prevent direct client mutation.
4. Define legacy-row treatment without inventing historical actors. If evidence is missing, leave the row unresolved and block settlement.
5. Test with two distinct finance-admin identities, including that Admin A cannot mark their own approval paid, Admin B can do so once, duplicate/racing settlement cannot create a second journal, and seller/admin access boundaries hold.

## Other inspected SECURITY DEFINER functions

- `request_seller_payout`: authenticated execution; requires an approved seller profile, validates amount/method/masked destination/idempotency key, serializes idempotency and seller requests, calculates approved commissions net of adjustments and reserves. It uses `search_path = '', pg_temp`. Further runtime race and RLS tests remain necessary.
- `admin_review_payment`: authenticated execution; requires finance-admin role, locks payment and order rows, checks amount/evidence and records review. It uses an empty search_path. Runtime and negative-path tests remain necessary.
- `admin_set_user_role`: authenticated execution; requires super_admin and writes an audit record. Review role-escalation and last-super-admin safeguards before production.
- `create_digital_product_order`: authenticated execution; requires enabled feature, published product, blocks self-purchase, and uses checkout idempotency. File transfer remains separately gated.
- `claim_digital_product_download`: ACL is service_role only in the inspected catalog; function itself checks authenticated identity and delivery ownership/expiry/limit. `finalize_digital_product_download` is service_role-only and explicitly checks the JWT role. Verify the Edge Function/backend path and private Storage policies end-to-end before enabling delivery.
- `post_journal_entry`: service_role-only ACL in the inspected catalog; it checks balanced positive totals and idempotency. Verify journal-line constraints and service-role invocation path before production.

## RLS and trigger observations

- RLS was enabled for every table returned by the 44-table inventory.
- Policies include owner/participant reads and writes for feature tables, finance reads for payment/payout/refund reviews, and admin reads for audit logs.
- Journal entries and lines have immutability triggers; digital product seller updates and campaign owner writes have guard triggers.
- RLS enabled does not by itself prove policy correctness. Policy expressions, grants, Storage policies, Auth role claims, and RPC execution need dedicated negative tests.

## Release decision

- Live Staging schema compatibility with current main: NOT APPROVED.
- Seller payout settlement: BLOCKED pending database-enforced maker-checker evidence and two-admin tests.
- Digital file delivery: BLOCKED pending end-to-end private Storage and service-role path validation.
- Live migrations: NOT APPLIED.
- Project selection as canonical: OPEN.

No payment provider has been selected or enabled. No money has been moved. No credentials or external access were requested.

## Follow-up remediation prepared in GitHub

A Staging-specific, non-active migration draft is now present at `supabase/ops/drafts/staging_payout_maker_checker_2026-12-21.sql`. It is deliberately separate from the main-schema migration history. It:
- Adds distinct approval, payment and rejection actor/time fields.
- Refuses to apply when legacy payouts are already under review, approved, processing, paid or rejected; historical actor evidence must be resolved first.
- Enforces that the payer differs from the approver.
- Writes append-only payout transition events.
- Requires transfer proof and an existing seller-liability plus provider-clearing ledger account before marking paid; posts a balanced idempotent journal through the existing journal RPC.
- Does not initiate a provider transfer or enable production settlement.

A disposable Staging-shaped PostgreSQL fixture and two-admin runtime test have been added:
- `supabase/tests/staging_payout_maker_checker_fixture.sql`
- `supabase/tests/staging_payout_maker_checker_runtime.sql`

A dedicated GitHub Actions job was added to apply the draft only to disposable PostgreSQL and test Admin A approval, Admin A self-settlement denial, Admin B settlement, duplicate settlement denial, journal idempotency, event count, and rejection reason enforcement. The latest workflow run is pending at the time of this update. Until it passes, the draft is not considered tested and must not be applied.

## Digital delivery Storage review

Read-only Storage inspection found one private bucket, `digital-deliveries`, with a 100 MiB object limit and no MIME allowlist. The only inspected `storage.objects` policies permit approved sellers to upload under their own user-ID folder and sellers to read their own delivery objects. No direct buyer read policy exists. This is appropriately fail-closed for direct access, but buyer delivery depends on a trusted service-role backend/Edge Function path. That backend path and signed-URL lifetime were not verified in this review. Keep digital delivery disabled until the complete Auth → entitlement claim → service-role object read → short-lived signed URL flow and download-count race tests pass. Do not add a broad buyer Storage read policy.

## Remaining blockers

- Staging migration draft CI is pending; no live migration has been applied.
- Provider eligibility and API onboarding for marketplace seller payouts are not completed. The database draft records an externally completed transfer only; it does not send money.
- The existing Staging ledger inventory has a global `cash_clearing` asset account but no observed seller-specific liability accounts. The new draft therefore blocks paid transition until each seller's liability account is correctly provisioned and the balanced journal path is tested.
- Staging-to-main schema reconciliation and canonical project selection remain open.
- Auth lifecycle browser tests and two real Admin-account tests remain unrun.

## Additional refund maker-checker finding and draft fix

Read-only inspection also found that the current Staging `admin_complete_refund` function checks finance-admin membership and records a completion review, but does not require the completing administrator to differ from `refunds.approved_by`. This is a second two-person-control gap for money movement.

The Staging-specific draft now adds `completed_by` and `completed_at`, enforces a different completion actor, and retains the existing balanced refund and commission-reversal journal logic. It aborts if legacy completed refunds exist without attributable completion evidence. The disposable fixture/runtime test now includes an Admin A approval / Admin A denial / Admin B completion case. This draft remains non-active until its dedicated CI job passes.

## Updated CI work

The first dedicated Staging CI attempts exposed test-harness defects (the runtime test applied the migration twice, then the fixture had an unterminated dollar-quoted function body). These are test-only issues, not live database changes. The duplicate application was removed and the fixture delimiter corrected. A later CI run is in progress; no success claim is made until that run completes.

## Broader SECURITY DEFINER ACL checks

A catalog-wide read-only check of public SECURITY DEFINER functions found:
- Every inspected SECURITY DEFINER function has an explicit `search_path` setting.
- No inspected public SECURITY DEFINER function grants EXECUTE to PUBLIC or `anon`.
- Service-role-only functions include the private digital-download claim/finalize and journal-posting paths; authenticated RPCs are separately role-gated in their bodies.

This is a positive catalog-level result, not a substitute for per-function authorization tests. Runtime negative-path coverage is still required for role escalation, payment/refund transitions, campaign moderation, and the service-role download path.

## Deployed digital-download Edge Function source review

Staging has one ACTIVE Edge Function, `digital-product-download`, with JWT verification enabled. Its source:
- Requires a Bearer token and validates it with Supabase Auth.
- Uses service-role access only server-side, and filters the delivery row by both delivery ID and authenticated customer ID.
- Checks expiry and the apparent download limit before creating a signed URL.
- Creates a private-bucket signed URL with a 60-second lifetime.
- Calls the database finalization RPC, which atomically enforces the download limit before returning the URL.

This is a positive source-level review. It is not a live end-to-end test. The function currently returns wildcard CORS (`Access-Control-Allow-Origin: *`); restrict this to the canonical frontend origin when that origin/project is selected. Keep the frontend digital-transfer release guard disabled until authenticated buyer tests, simultaneous download attempts, expired delivery, wrong-customer access, invalid JWT, and signed URL expiry are verified.

## CI validation result

GitHub Actions Run #484 (50663561033) completed successfully in all five jobs: static-checks, migration-release-gate, main payout-maker-checker tests, full-schema release gate, and the dedicated Staging payout/refund draft test. The Staging test applied the draft only to disposable PostgreSQL and passed Admin A approval, Admin A self-settlement denial, Admin B settlement, duplicate settlement denial, balanced idempotent journal, append-only event checks, refund Admin A/ B separation, and the concurrent B-vs-C settlement race (exactly one paid transition, one journal, one payout event sequence). This is disposable fixture evidence only; no live Staging migration or data change was performed.
