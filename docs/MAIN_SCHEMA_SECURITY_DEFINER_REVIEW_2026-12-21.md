# Main-schema SECURITY DEFINER review — 2026-12-21

## Scope and method

Static review of the canonical Main-schema migrations 001–010, four Main-specific compatibility sources, and forward-only refund migration `20261221100000` on branch `finance-settlement-main-schema`. This is a source review plus disposable CI coverage, not an independent third-party penetration test and not a live Supabase database advisor run.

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
The Main catalog compatibility assertions, refund SECURITY DEFINER search_path/ACL matrix, and full refund/payout runtime suite passed in GitHub Actions run `50831739385` on code commit `fcc9007b588c9aff38ee9893e2ef93d9da5b74e6`. This includes the final forward-only migration version `20261221100000` and updated release guards.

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

The live Main project has later applied Seller NET, seller legal-document, profile-grant, and product Storage changes after the canonical marketplace 001–010 set. The disposable CI fixture now applies the four recovered Main-specific compatibility sources and asserts the captured current marketplace catalog before applying refund version `20261221100000`. Run `50831739385` passed the full refund, payout, item-level download, and concurrency suite against that fixture. This is not a full historical replay: the first 16 legacy SQL sources and legacy game-wallet cleanup source remain unavailable. Migration `20261221100000` is not applied to Main. No live schema was changed during this inspection.


## Focused refund SECURITY DEFINER review — forward-only version 20261221100000

The five lifecycle RPCs and two download-entitlement helpers were reviewed in source:

- `request_order_refund`: derives buyer from `auth.uid()`; locks the customer order and payment; validates order/payment state, item membership, BDT currency, positive amount and reason; caps cumulative requested/approved/settled amounts at both the order-item line total and captured payment.
- `cancel_order_refund_request`: permits only the owning buyer to cancel a still-`requested` refund.
- `admin_review_order_refund`: requires an active admin, rejects NULL/unsupported decisions, prevents self-review, and requires a substantive rejection reason.
- `confirm_order_refund_settlement`: requires an active admin distinct from buyer and approver; records a private confirmation and makes same-admin retries idempotent.
- `record_verified_order_refund`: requires the `service_role` JWT role, exact matching authenticated confirmer evidence, active admin attribution, an approved request, unique provider reference, captured-payment cap, balanced journal, and protection for outstanding seller payout reservations. Cumulative component allocation uses deterministic largest-remainder ordering by remainder then account ID.
- `get_entitled_product_file` and `can_read_digital_product_file`: both require a current paid/partially-refunded order and exclude only the order item with a settled refund. Requests and approvals do not revoke access.

All seven public RPC/helper functions use an empty search_path and schema-qualified objects. Browser roles cannot execute the service-role settlement RPC; browser table writes to refund history/allocations/confirmations remain revoked. Trigger-only history functions are not granted to browser roles.

No additional source-level authorization flaw was identified in this pass. This is not an independent security review; the remaining blockers above still apply, particularly real provider verification, Supabase advisors, and deployed browser smoke tests.
