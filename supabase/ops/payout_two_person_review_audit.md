# TakiyaHub — Seller Payout Two-Person Review Audit
Date: 2026-12-20

## Scope and environment
- Read-only inspection of isolated Supabase project TakiyaHub-Staging (`gfayftyjrbpxnajxtcve`).
- No production database, frontend deployment, payout, or external provider was changed.
- Staging contains `payouts`, `payout_reviews`, `commissions`, `commission_adjustments`, `ledger_accounts`, `journal_entries`, and `journal_lines`.
- The current primary TakiyaHub project (`botosranvfrifjfudbtc`) does not yet expose the marketplace payout schema; the old Takiya Win project is inactive. Do not apply marketplace migrations to either project without a separately reviewed cutover plan.

## Verified current payout controls
- `public.request_seller_payout` requires an authenticated, approved seller, validates the request, uses an idempotency key and advisory lock, reserves outstanding requested/under-review/approved/processing/paid payouts against net approved commission, and writes an audit log.
- `public.admin_review_payout` requires `is_finance_admin()`, rejects a seller acting on their own payout, validates a reason, locks the payout row, requires payment proof before marking paid, and writes a `payout_reviews` record.
- `payout_reviews` has a unique constraint on `(payout_id, decision)`.
- Seller read access is scoped to the seller; finance admins can read payout rows and payout review rows. Direct write policies were not present in the inspected RLS policy list.

## Confirmed two-person approval gap
The current `admin_review_payout` function allows the same finance administrator to:
1. mark a payout `approved`; then
2. call the same function again to mark it `paid`.

The function checks that the actor is not the seller, but it does not require the `paid` reviewer to differ from the person recorded in the prior `approved` review. The `payout_reviews` table stores the separate decision records, but no independent-reviewer rule is enforced. Therefore two-person approval is NOT complete.

## Required safe remediation before payout activation
1. For `p_decision = 'paid'`, require an existing `approved` review for the same payout whose `reviewer_id <> auth.uid()`.
2. Require the payout status to be `approved` or `processing` and a non-empty externally verifiable transfer reference/proof.
3. Keep the approval review immutable and preserve both reviewer identities in `payout_reviews`; do not rely only on the mutable `payouts.reviewed_by` field.
4. Restrict valid state transitions so a payout cannot be re-approved/rejected/paid through an unintended sequence.
5. Keep idempotency and row locking; add concurrent duplicate-settlement tests.
6. Test with two distinct finance-admin identities: same reviewer must fail the paid step; second reviewer must succeed once; a third/replayed paid action must fail.
7. Add negative tests for seller, customer, unauthenticated and unrelated admin roles.
8. Verify table grants and RLS separately from RPC authorization. Do not blanket-revoke authenticated execution from all SECURITY DEFINER functions: some are intentionally authenticated RPCs and must be reviewed individually.

## Other release blockers observed
- Staging Supabase security advisor reports 32 authenticated-callable SECURITY DEFINER functions. Each requires function-specific review and signed-JWT positive/negative tests; the payout RPC is among the findings.
- Four internal tables (`journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`) have RLS enabled without policies. The advisor classifies these as informational; confirm that no direct API grants exist before considering them safe.
- No staging Auth users were present in the earlier release-gate audit, so two-person runtime tests have not been performed.
- No payout provider/API is selected or configured. Current database workflow records external payment proof; it does not send money.
- PR #1 remains open, draft, and unmerged. The production schema and staging marketplace schema are not ready for a blind merge/deploy.

## Status
Read-only audit completed. Two-person approval is a confirmed implementation gap, not a completed feature. No live database changes were made.
