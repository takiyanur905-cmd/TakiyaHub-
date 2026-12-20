# Staging SECURITY DEFINER RPC review — 2026-12-20

## Scope and method

Read-only review of Supabase project `gfayftyjrbpxnajxtcve` (TakiyaHub-Staging), using the live Security Advisor and catalog queries against `pg_proc`, function definitions, `has_function_privilege`, and configured function `search_path`.

No SQL writes, grants, revokes, migrations, deployment, payment action, or production change was performed.

## Verified advisor result

At the observed time (2026-12-20 15:20:14 UTC), Supabase Security Advisor reported 32 functions in `public` that are SECURITY DEFINER and executable by `authenticated`. The same catalog check found that none of these 32 are executable by `anon`. Each function uses an empty `search_path` (some additionally include `pg_temp`), reducing search-path object-shadowing risk. This is a WARN requiring function-by-function authorization review, not proof that all 32 are exploitable.

## Function-by-function classification

### A. Admin/finance operations — explicit role guard observed

| Function | Observed authorization/control |
|---|---|
| `admin_affiliate_reconciliation` | Requires signed-in user and `super_admin`, `finance_admin`, or `analyst`. |
| `admin_campaign_reconciliation` | Requires signed-in user and `super_admin`, `finance_admin`, or `analyst`. |
| `admin_complete_refund` | Requires signed-in finance admin; requires provider reference, proof and reason; only approved/processing refund; posts ledger records. **Maker-checker gap:** no check that completer differs from `approved_by`. |
| `admin_finance_reconciliation` | Requires signed-in user and `super_admin`, `finance_admin`, or `analyst`. |
| `admin_list_affiliate_programs` | Requires signed-in `super_admin`, `content_admin`, or `seller_admin`; validates paging/filter inputs. |
| `admin_list_paid_campaigns` | Requires signed-in `super_admin`, `content_admin`, or `finance_admin`; validates filters. |
| `admin_list_seller_applications` | Requires signed-in `super_admin` or `seller_admin`; validates status filter. |
| `admin_list_users` | Requires signed-in `super_admin`, `support_admin`, or `seller_admin`; phone field is returned only for super/support roles. |
| `admin_moderate_listing` | Requires signed-in content/seller admin role; table names are allow-listed; identifiers are quoted with `format('%I',...)`; blocks moderator acting on own listing. |
| `admin_review_affiliate_program` | Requires signed-in admin role; blocks program owner reviewing own program; validates state/decision. |
| `admin_review_paid_campaign` | Requires signed-in campaign admin role; blocks campaign owner reviewing own campaign; validates state/decision. |
| `admin_review_payment` | Requires signed-in finance admin; blocks customer reviewing own order payment; checks payment evidence and amount/order state. |
| `admin_review_payout` | Requires signed-in finance admin; blocks seller reviewing own payout; requires proof to mark paid. **Maker-checker gap:** the same finance admin can approve and later mark the payout paid. |
| `admin_review_refund` | Requires signed-in finance admin; blocks requester reviewing own refund; only requested refunds can be reviewed. |
| `admin_review_seller` | Requires signed-in `super_admin` or `seller_admin`; blocks seller reviewing own application. |
| `admin_set_user_role` | Requires `super_admin`; assignable roles are allow-listed; audit log is written. |

### B. Authenticated user-scoped/business operations

| Function | Observed authorization/control |
|---|---|
| `affiliate_commission_statement` | Requires authentication; returns the caller's own affiliate commission statement. |
| `attribute_affiliate_order` | Requires authentication; order must belong to caller and be in eligible state; blocks self-referral and duplicate attribution. |
| `create_affiliate_click` | Requires authentication; active program required; blocks program owner self-referral; click referrer is caller. |
| `create_digital_product_order` | Requires authentication. Ownership/price/state/idempotency controls still require complete parameter-path and runtime testing. |
| `current_user_roles` | Reads roles for `auth.uid()` only. |
| `has_any_role` | Checks supplied role names against rows for `auth.uid()` only; returns a boolean, not another user's role data. |
| `is_approved_seller` | Parameter is constrained to `auth.uid()`; checks approved seller profile and seller role. |
| `is_finance_admin` | Checks caller's own finance-admin role. |
| `request_campaign_checkout` | Requires authentication. Order ownership, campaign eligibility, amount and idempotency controls need full path/runtime verification. |
| `request_refund` | Requires authentication; checks payment/amount and outstanding refund amount before creating request. |
| `request_seller_payout` | Requires authentication; seller must be approved; idempotency and seller-row locking; payable commissions minus adjustments/reservations are checked. |
| `seller_commission_statement` | Requires authentication and seller role; filters all statement data to caller's own seller ID. |
| `seller_deliver_digital_product` | Requires authentication; validates seller-owned storage path/object, paid seller order, product ownership/status/version and product/order match. |
| `submit_campaign_manual_payment` | Requires authentication; payment order must belong to caller; only pending manual-review payment; method and transaction reference validated. This records evidence, not a gateway transfer. |
| `submit_seller_application` | Requires authentication; writes application for `auth.uid()`; validates name and allowed state transitions. |

### C. Authenticated catalogue read

| Function | Observed behavior |
|---|---|
| `list_published_digital_products` | No `auth.uid()` check in body; returns only published digital products when the feature flag is enabled, capped at 100. It is not executable by `anon` under the observed ACL. Decide whether catalogue browsing should be anonymous; if yes, expose a deliberately public, minimal read endpoint rather than broadly granting access to privileged functions. |

## Priority findings

1. **High — payout maker/checker separation is missing.** `admin_review_payout` checks that the actor is not the seller, but does not compare the actor with the earlier approver. A finance admin can approve and mark paid. Require distinct `approved_by` and `paid_by` identities and record immutable transition history before payout release.
2. **High — refund approval/completion separation is missing.** `admin_complete_refund` checks finance-admin role and refund state but does not reject the approver completing the same refund. Add a distinct completion actor and audit evidence; verify provider settlement independently.
3. **Medium — SECURITY DEFINER exposure remains intentional but sensitive.** All 32 are reachable by authenticated users, though none by anon in the observed catalog. Retain only if each is an intended API; otherwise revoke the specific role grant or move internal helpers to a non-exposed schema after dependency review. Do not blanket-revoke.
4. **Medium — role helper functions are caller-scoped.** `has_any_role`, `current_user_roles`, `is_finance_admin`, and `is_approved_seller` appear to answer only for the current caller. Preserve the self-scope; do not add arbitrary user-ID parameters.
5. **Medium — catalogue function is authenticated-only at the ACL level.** Its body intentionally selects published rows only, but anonymous browsing behavior must be a product decision.
6. **Follow-up — business RPCs need end-to-end negative tests.** The source-level checks are promising, but do not prove runtime behavior under concurrent calls, malformed identifiers, cross-account access, stale JWTs, or changed role membership.

## Release blockers / not yet verified

- No controlled customer, seller, finance-admin, or super-admin test identities were available for authenticated negative/positive runtime testing.
- No concurrency tests for payout/refund idempotency or maker-checker enforcement.
- No external provider settlement was performed or verified.
- The 32 WARN findings should remain tracked until the API inventory is approved and each endpoint has an explicit access contract.
- Four INFO findings remain: RLS enabled with no policies on `journal_entries`, `journal_lines`, `ledger_accounts`, and `user_roles`. Review grants and intended access paths; do not assume INFO means exposed or add broad policies blindly.

## Recommended next steps (draft only)

1. Design two-person payout approval/settlement and refund approval/completion fields and transition constraints.
2. Produce a complete RPC contract matrix: caller role, ownership predicate, mutable tables, side effects, idempotency, and expected error cases.
3. Build tests using explicitly authorized controlled accounts; do not create identities or use customer credentials without approval.
4. Review function execute ACLs against the intended frontend call inventory; remove only confirmed unnecessary grants after dependency checks.
5. Re-run the Security Advisor and catalog query after any approved change.

**Status:** Read-only source/catalog audit completed for the 32 advisor-listed functions. Not a penetration test, not a production security certification, and no database changes applied.
