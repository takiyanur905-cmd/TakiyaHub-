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


## Live Supabase follow-up: SECURITY DEFINER ACL and payout implementation (2026-12-21)

A second read-only catalog pass was performed against the live Staging project after CI run #484. No SQL writes or DDL were issued.

### ACL classification

- The initial catalog pass recorded 37 public SECURITY DEFINER functions; a fresh count and row-by-row ACL read-back on 2026-12-21 found 40.
- 32 are executable by `authenticated`; none of the 40 inspected functions is executable by `anon` or `PUBLIC`.
- Eight are not executable by authenticated users: trigger functions `adjust_affiliate_commission_after_refund`, `create_affiliate_commission_after_payment`, `guard_campaign_owner_writes`, `handle_new_auth_user`, `sync_campaign_payment_approval`; and service-role-only/internal functions `claim_digital_product_download`, `finalize_digital_product_download`, `post_journal_entry`. (The trigger functions are not API-callable; internal functions remain restricted.)
- The 32 authenticated-executable SECURITY DEFINER functions are not automatically vulnerabilities. Most admin functions contain explicit role checks; seller/customer functions generally bind operations to `auth.uid()`. The linter warning is an exposure inventory that requires review, not proof of exploitability.
- Helper functions `has_any_role` and `is_finance_admin` are authenticated-executable. Their callers run with SECURITY DEFINER privileges, so direct authenticated execution is not required for those internal calls; evaluate revoking direct EXECUTE from authenticated after confirming no frontend or other direct RPC caller depends on them.
- `list_published_digital_products()` is authenticated-executable and does not contain an `auth.uid()` check in its definition. This may be an intentional signed-in catalog endpoint, but its output and intended anonymous-vs-authenticated access contract should be confirmed before changing grants.
- `affiliate_commission_statement()`, `attribute_affiliate_order(...)`, `create_affiliate_click(...)`, `create_digital_product_order(...)`, `request_campaign_checkout(...)`, `request_refund(...)`, `request_seller_payout(...)`, `seller_deliver_digital_product(...)`, `submit_campaign_manual_payment(...)`, and `submit_seller_application(...)` require focused negative-path tests for ownership, replay, and state transitions. The presence of `auth.uid()` in source alone does not establish the full authorization contract.

### Live payout and refund function read-back

The live Staging definitions were re-read directly:
- `admin_review_payout(p_payout_id uuid, p_decision text, p_reason text, p_proof_uri text)` requires `is_finance_admin()`, locks the payout row, and checks valid status/proof. It does not persist separate approval and settlement actors and does not enforce that the actor marking `paid` differs from the approver. It updates the shared `reviewed_by` field for the paid transition. This confirms the maker-checker blocker.
- `admin_review_refund(...)` checks finance-admin membership and requester separation at approval, but the live `admin_complete_refund(...)` does not enforce a different completing admin from the approver. This confirms the refund maker-checker blocker.
- The already prepared Staging draft is the candidate remediation, but it remains unapplied. The draft's CI evidence does not change the live database.

### Edge Function read-back

The active `digital-product-download` source was re-read. It validates the JWT with Auth, constrains the delivery lookup to both delivery ID and authenticated customer ID, uses service-role access server-side, and creates a 60-second signed URL before atomically finalizing the download count. Wildcard CORS remains configured. No live CORS edit was made because the canonical production frontend origin is not yet selected.

### Remediation decision

1. Do not blanket-revoke EXECUTE from all 32 functions; that would break legitimate customer/seller/admin workflows.
2. Build a per-function access matrix (intended caller, role/ownership predicate, direct frontend RPC usage, anon/authenticated/service-role grant) and negative tests before any ACL migration.
3. Prioritize two-admin payout/refund transitions and review direct helper-function exposure.
4. Confirm whether the product catalog RPC is intended for signed-in users only or public visitors.
5. Keep payout settlement and digital file delivery disabled. No live migration, grant change, CORS change, or payment operation was performed.


## Frontend-to-live RPC compatibility check

The current GitHub `main` `app.js` was read back and compared with the live Staging SECURITY DEFINER RPC inventory. This is source-level comparison only; the frontend is not connected to Staging (its browser config remains empty).

- Current frontend calls main-generation RPCs such as `get_seller_payable_summary`, `get_seller_order_items`, `create_order`, `apply_as_seller`, `admin_review_seller_payout`, `cancel_seller_payout_request`, and `get_entitled_product_file`.
- Staging exposes a different generation, including `seller_commission_statement`, `request_seller_payout`, `admin_review_payout`, `seller_deliver_digital_product`, and the `digital-product-download` Edge Function. The names and argument contracts are not interchangeable.
- The current frontend calls `request_seller_payout` with `p_amount_minor` and `p_seller_note`; live Staging defines it with `p_amount_paisa`, `p_method`, `p_destination_masked`, and `p_idempotency_key`. A direct connection would fail or be incompatible; do not bridge this by renaming parameters without an explicit data/API contract.
- The frontend's payout admin call is `admin_review_seller_payout` with `p_request_id`, `p_action`, `p_admin_note`, and `p_transfer_reference`; Staging's function is `admin_review_payout` with `p_payout_id`, `p_decision`, `p_reason`, and `p_proof_uri`. The Staging function also lacks the required two-admin separation in its live definition.
- Only two names from the inspected Staging warning inventory appear as literal strings in current `app.js` (`admin_review_seller` and `request_seller_payout`); the latter is still argument-incompatible. This does not establish compatibility through other clients, dashboards, or backend services.

Decision: do not populate `config.js` with the Staging URL/key and do not enable the frontend against Staging. The correct next engineering task is a documented API/schema adapter or a deliberate migration to one canonical schema, with end-to-end tests; a blind RPC rename is unsafe.


## ACL count correction — fresh live read-back (2026-12-21)

A fresh aggregate count and row-by-row ACL query against live Staging returned 40 public SECURITY DEFINER functions: 32 executable by authenticated, zero executable by anon, and zero executable by PUBLIC. Eight are not executable by authenticated: five trigger functions and three internal/service-role-only functions. This corrects the earlier 37-function inventory count; no ACL or database changes were made. The count is based on PostgreSQL privilege checks for the roles shown, not a full review of every function body's authorization logic.


## Focused helper and catalog RPC review (2026-12-21)

A further read-only source inspection covered the three previously flagged SECURITY DEFINER RPCs:

- `has_any_role(text[])` is owned by postgres, uses an empty search_path, and checks `user_roles.user_id = auth.uid()` before matching the requested role. This is caller-bound; direct authenticated EXECUTE still exposes a generic role-membership predicate, so keep it in the access-matrix review rather than assuming it is necessary for direct browser calls.
- `is_finance_admin()` is owned by postgres, uses an empty search_path, and returns true only when the current `auth.uid()` has `super_admin` or `finance_admin` in `user_roles`. The source is caller-bound. Direct EXECUTE is not itself a role-escalation path, but direct grant necessity should be confirmed against client call sites before changing it.
- `list_published_digital_products()` is owned by postgres, uses an empty search_path, and returns only rows whose product status is `published`, while the digital-products feature flag is enabled; it orders newest first and limits output to 100. It has no `auth.uid()` predicate, but the live ACL permits authenticated and denies anon/PUBLIC. This is therefore a signed-in catalog RPC, not an anonymous/public catalog endpoint under the inspected grants.

No ACLs, function definitions, data, or feature flags were changed. These findings narrow the access questions but do not clear the live payout/refund maker-checker blockers, frontend schema mismatch, or digital-delivery end-to-end test requirement.


## CI Run #490 confirmation (2026-12-21)

GitHub Actions Run #490 (50664114164), commit 601ed6dc90889f04b24056bda954be3576a71319, completed successfully in all five jobs: static checks, migration inventory/release gate, full-schema PostgreSQL release gate, main payout maker-checker tests, and Staging payout/refund maker-checker draft tests. The Staging job log confirms the two-admin payout and refund runtime tests passed. Its concurrent settlement race also passed: exactly one payer, one journal and one paid transition; the losing concurrent attempt was rejected by the approved-state guard. All of this ran against disposable PostgreSQL fixtures. It does not authorize applying the draft to live Staging, and no live SQL writes or DDL were performed.


## Fresh live payout/refund activation preflight (read-only, 2026-12-21)

A new aggregate SELECT-only check against live Staging returned: 0 payout rows; 0 payouts in under_review/approved/processing/paid/rejected; 0 refund rows; 0 completed refunds missing an approver; 0 active seller-owned liability ledger accounts; and 1 active global cash_clearing account.

Interpretation:
- The current observed payout/refund data does not trigger the draft's legacy reviewed/finalized-row abort condition. This is only a point-in-time count; re-run immediately before any future migration.
- The seller-liability prerequisite is not met: there are currently no active seller-owned liability accounts. Therefore the draft's paid transition must continue to fail closed even if the schema remediation is later approved.
- The global cash-clearing account alone is insufficient to represent seller-specific payable liabilities. Do not create financial account rows or apply the draft without an approved account-mapping policy and owner sign-off.

No DDL, DML, account creation, payout, refund, or other live mutation was performed.


## Seller payable ledger source-of-truth gap — fresh live read-back (2026-12-21)

A further read-only review examined live Staging ledger accounts, constraints, journal tables, payout functions, and the payment-approval path.

Observed live ledger account catalog (all active, BDT):
- `cash_clearing`: global asset account.
- `refunds_payable`: global liability account.
- `seller_commission_reversal`: global expense account.
- advertising and sponsored-promotion revenue accounts.
- No seller-owned liability account exists.

Schema facts:
- `ledger_accounts.owner_user_id` references `auth.users(id)`; account codes are globally UNIQUE; account types are constrained to asset/liability/equity/revenue/expense.
- `journal_entries.idempotency_key` is UNIQUE.
- `journal_lines` enforce one-sided positive debit/credit lines, and deferred balance guards exist.
- Journal amounts are stored in paisa.
- The live `post_journal_entry` function checks positive balanced totals and idempotency, and rejects inactive accounts. It does not itself enforce that a seller-owned payable account matches a payout's seller; the draft's lookup is what attempts that binding.

Critical accounting gap:
- Live `admin_review_payment` approves the order payment, marks the order paid, and creates an `approved` row in `commissions` for the seller.
- That path does not create a seller-payable journal entry or otherwise credit a seller liability account.
- The inspected live `journal_entries` query returned no rows, and the commissions table query returned no rows at the time of inspection. This is a point-in-time observation, not proof that future activity will remain empty.
- Therefore, merely creating seller-owned liability accounts would not make payout accounting correct. The source-side earning recognition must first be designed and tested so approved seller earnings are posted to the corresponding liability subledger exactly once, with refunds/commission adjustments and platform fees handled consistently.
- The payout draft's settlement journal (debit seller liability, credit cash clearing) is only the settlement half of the accounting lifecycle. Without the matching earning-recognition posting, the liability account would have no defensible balance/source-of-truth.

Design constraints before implementation:
1. Decide whether each seller receives a dedicated ledger account (globally unique deterministic account_code plus owner_user_id) or whether a shared control account is reconciled to a seller subledger. Do not create accounts until this policy is approved.
2. Define the exact earning event and amount basis from the canonical order/commission contract. Do not assume `subtotal_paisa - commission_paisa` until order columns, refunds, taxes, discounts, and commission semantics are confirmed.
3. Make earning recognition, refund reversals/adjustments, and payout settlement idempotent and transactionally linked to source records.
4. Reconcile seller statement totals against ledger balances and payout reservations, including concurrent order/refund/payout cases.
5. Add disposable PostgreSQL tests for sale recognition, partial/full refund, commission reversal, duplicate events, and payout settlement before any live migration.

No live DDL/DML, ledger-account creation, journal posting, payout, or refund operation was performed. Keep payout settlement disabled. This finding supersedes the earlier assumption that the only missing payout accounting prerequisite was account provisioning: the upstream seller-earning ledger posting is also missing.
