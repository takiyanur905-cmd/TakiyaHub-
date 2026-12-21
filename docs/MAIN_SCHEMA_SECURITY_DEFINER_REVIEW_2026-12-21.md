# Main-schema SECURITY DEFINER review — 2026-12-21

## Scope and method

Static review of the canonical Main-schema migrations 001–011 on branch
`finance-settlement-main-schema`. This is a source review plus disposable CI
coverage, not an independent third-party penetration test and not a live
Supabase database advisor run.

Reviewed privileged routines include:
- `handle_new_user` — trigger-only Auth profile creation; copies only display
  name from user-editable metadata and leaves role at the database default.
- `is_admin` — reads the active admin role from `profiles`; it does not trust
  user-editable metadata.
- `apply_as_seller` — requires an authenticated active customer and serializes
  duplicate applications.
- `review_seller_application` and `review_product_listing` — admin checks
  are performed inside the routines.
- `create_order` / `cancel_unpaid_order` — bind customer identity to
  `auth.uid()`; prices and seller ownership are loaded from database rows.
- `can_read_digital_product_file` / `get_entitled_product_file` — recheck
  paid-order entitlement against the authenticated buyer.
- `record_verified_order_payment` — service-role-only; intended for a backend
  after provider webhook signature and amount verification.
- `admin_review_seller_payout` — authenticated active admin, row lock,
  separate approver/payer, ledger balance and transfer-reference checks.
- Refund request/review/settlement routines in forward-only migration `20261221100000`.

All reviewed SECURITY DEFINER routines set an empty search_path and use
schema-qualified application objects. Browser-facing privileged RPC grants
are narrowed; payment and refund settlement routines are service-role-only.
Direct financial table writes are denied to browser roles, and posted ledger
and refund history is append-only.

## Finding fixed on this branch

**High — refund settlement confirmer could be caller-asserted.** The initial
refund settlement RPC accepted `p_settled_by` from its service-role caller.
Although the function checked that the UUID belonged to an active admin and
differed from the approver and buyer, the database had no proof that this
administrator had actually confirmed settlement in an authenticated session.
A backend bug could therefore pass another admin's UUID and bypass the
maker-checker evidence boundary.

**Correction:** forward-only refund migration `20261221100000` adds a private, immutable
`refund_settlement_confirmations` record. A distinct active finance admin
must call `confirm_order_refund_settlement(uuid)` through an authenticated
session. The service-role settlement RPC now requires its supplied actor to
match that recorded confirmation. The table has RLS enabled, no browser table
privileges, and immutable update/delete/truncate guards. Runtime tests now
record confirmation for each refund before service-role settlement.

## Remaining limitations / release blockers

1. CI runs on a disposable PostgreSQL fixture. It does not prove real Supabase
   Auth email delivery, login/session refresh, password recovery, or browser
   cookie behaviour.
2. The provider webhook/backend must verify provider signatures, payment/refund
   status, exact amount, currency, merchant account, and idempotency before
   invoking service-role settlement. The database cannot independently prove
   that external money movement occurred.
3. Real browser smoke tests require an approved deployed environment and
   explicit deployment authorization. No live database migration, merge, or
   deployment is authorized by this branch work.
4. Run Supabase database advisors against the actual Main project before
   production. This source review cannot substitute for project-specific
   advisor findings or an independent security review.

## Verification

The updated disposable runtime test covers authenticated second-admin
confirmation, service-role-only settlement, refund idempotency, cumulative
Largest Remainder allocation, balanced journals, and refund-after-payout debt.
The corresponding GitHub Actions run must pass before this change is considered
verified.

## Read-only live Main-project comparison

A read-only Supabase project inspection on 2026-12-21 found 14
`authenticated_security_definer_function_executable` lint warnings. The
affected routines are all denied to `anon`; the sampled routines set an empty
search_path. Several are intentionally authenticated RPCs (for example,
customer order creation/cancellation, seller-owned payout requests, seller
order/payable reads, and admin operations with in-function active-admin
checks). The linter warning alone does not establish an authorization bypass.
The live project should retain these only where the authenticated API is
intentional and the function body enforces the relevant owner/admin predicate.

The live Main project's migration history includes later migrations for
Seller NET accounting and other changes after migration 010, while migration
011 refund lifecycle is not yet applied there. The branch's disposable CI
currently validates the repository's eleven-file canonical migration set; it
does not establish compatibility with every later live Main migration.
Therefore migration `20261221100000` must not be applied to live Main until a schema
reconciliation/rebase and disposable integration test against the current live
migration chain have passed. No live schema was changed during this inspection.
