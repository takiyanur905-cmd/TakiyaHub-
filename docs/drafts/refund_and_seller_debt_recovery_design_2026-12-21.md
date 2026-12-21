# Refund and Seller Debt Recovery — Draft Design Only

Date: 2026-12-21
Status: DESIGN DRAFT ONLY — NOT A MIGRATION; NOT APPROVED FOR APPLICATION.

## Scope and current verified model

The current primary project is `botosranvfrifjfudbtc`. Its marketplace model contains:
- `orders`, `order_items`, and `payment_records`
- `ledger_accounts`, `ledger_transactions`, and `ledger_entries`
- Seller payable is a seller-specific liability account. Its signed balance is `sum(credit_minor - debit_minor)`.
- Verified order payment posts a balanced journal: debit payment clearing; credit seller payable for seller gross less allocated marketplace commission; credit marketplace commission revenue.
- Multi-seller marketplace commission is allocated by Largest Remainder in `record_verified_order_payment`.
- `request_seller_payout` reserves requested/approved payout amounts and checks the seller payable balance.
- `admin_review_seller_payout` requires a different admin to confirm payment than the admin who approved it; it posts a balanced payout journal after an external transfer reference is supplied.

There are currently no refund tables or refund RPCs in this primary schema. Refund handling must therefore be designed as a complete lifecycle, not patched into a nonexistent refund record.

## Non-negotiable accounting rules

1. Seller NET is seller payable, not marketplace revenue.
2. A refund reduces Seller NET proportionally; it must not be counted as marketplace income.
3. Refund allocation across sellers must be deterministic and use Largest Remainder for leftover minor units.
4. If seller payable has already been paid out, a later refund may make that seller's liability balance negative. Preserve that negative balance as seller debt; do not clamp it to zero.
5. Future verified earnings credit the same seller liability account and first offset any negative balance. Payout requests must remain blocked until the signed available balance, after open reservations, is positive.
6. Customer refunds are external transfers unless/until a payment-provider refund API is separately integrated. A database status change alone must never claim money was sent.
7. All financial postings must be immutable, balanced, transactional, and idempotent.

## Proposed lifecycle

Create a refund request tied to one verified payment and its order:
- `requested`: customer or authorized support actor submitted amount and reason.
- `approved`: finance admin approved the request; approval does not post cash movement.
- `rejected`: finance admin rejected with a mandatory reason.
- `processing`: external refund transfer is being arranged; not yet claimed as completed.
- `completed`: only after transfer evidence/reference is verified and the accounting journal posts.
- `failed` / `cancelled`: terminal or controlled recovery states; must not consume refundable balance.

A second finance admin should verify/complete an approved refund if the same maker-checker control is adopted. The exact actor separation should be enforced server-side, not only in the UI.

## Refund amount and allocation

- Lock the order and verified payment row before checking remaining refundable amount.
- Sum all non-rejected/non-failed/non-cancelled refund requests against the captured payment; reject any request that would exceed the captured amount.
- Serialize concurrent refund requests and completions by locking the payment/order in a consistent order.
- Allocate the cumulative customer refund amount across seller gross using the original order-item seller gross weights and Largest Remainder. Deterministic tie-break: seller UUID ascending.
- Calculate cumulative marketplace commission reversal proportionally against the original order commission and captured amount, using integer floor for the cumulative target; post only the incremental difference from previously posted commission reversals.
- For each seller, calculate the seller-payable reversal as that seller's allocated gross refund less that seller's allocated commission reversal. The allocation must sum exactly to the customer refund amount.
- Debit each seller's payable liability by its seller-payable reversal; debit marketplace commission revenue by the commission reversal; credit payment clearing by the total customer refund.
- Assert journal debits equal credits before marking completed.
- Store a unique journal reference for each refund completion and enforce a unique refund-to-journal link. Retrying the same completion must return the prior result and must not double-post.

## Negative Seller Payable / debt recovery

The seller liability account is already signed:
`balance = credits - debits`.

Example:
- Seller payable before payout: 10,000 minor units.
- Seller payout already posted: 10,000.
- Later refund reduces Seller NET by 2,500.
- Seller liability becomes -2,500 (seller owes marketplace).
- Future verified order earnings credit 1,000: balance becomes -1,500.
- Future verified earnings credit 2,000: balance becomes +500.
- Only the positive balance, less open payout reservations, is eligible for a new payout.

Do not create a second independent debt counter unless reconciliation proves the ledger cannot represent this. A separate debt table risks double counting. The seller statement should expose the negative balance as debt and show available payout as zero while negative.

## Payout concurrency and invariants

- Keep the per-seller liability account row lock in payout request creation.
- Refund completion must lock the same seller liability account rows before posting; for multi-seller refunds, lock accounts in seller UUID order to avoid deadlocks.
- Both payout reservation and refund posting must use a consistent locking strategy.
- Recompute signed balance after locks are acquired; never trust a stale UI summary.
- Include all active payout states in reserved funds. At minimum: requested and approved. If processing is introduced, it must also reserve funds. Paid amounts are already represented by ledger debits and must not be subtracted a second time.
- A payout must not settle if signed seller payable less active reservations is below the requested amount.
- Keep maker-checker approval and settlement, with settlement admin different from approver.
- Add idempotency keys or unique request tokens to prevent duplicate payout requests under retries.

## Required schema additions (proposal only)

A future migration may add:
- `refund_requests`: payment_id, order_id, requester_id, amount_minor, reason, status, created_at, updated_at, approved_by/at, rejected_by/at/reason, processing_by/at, completed_by/at, external_reference, evidence_uri.
- `refund_reviews` or append-only `refund_events`: actor, old/new status, reason, timestamp, evidence/reference snapshot.
- A unique journal linkage for completed refunds, or use a strict unique `ledger_transactions(reference_type, reference_id)` constraint if compatible with the existing schema.
- Necessary indexes and foreign keys, including payment/order consistency checks.
- RLS: customer sees only own requests; finance/admin roles see all; no direct client write to financial status fields.
- SECURITY DEFINER RPCs with empty search_path, strict auth/role checks, row locks, server-side state transitions, and revoked PUBLIC/anon execution.

Do not apply this list without reviewing the actual constraints, existing triggers, indexes, grants, and migration history.

## Required test matrix before implementation can be approved

1. Full refund before payout.
2. Partial refund before payout.
3. Full refund after seller has already been paid out.
4. Partial refund after payout.
5. Future earnings first offset negative seller payable.
6. Future earnings exceed debt; only residual can be requested.
7. Two simultaneous refund requests cannot exceed captured amount.
8. Two simultaneous refund completions cannot double-post.
9. Refund completion and payout request racing on the same seller account cannot overdraw payable.
10. Multi-seller refund allocation conserves every minor unit and uses deterministic tie-breaks.
11. Commission reversal cumulative rounding across multiple partial refunds posts only incremental deltas.
12. Duplicate completion retry does not create another journal.
13. Same admin cannot approve and complete if maker-checker is required.
14. Failed/rejected/cancelled refund does not reverse seller payable or commission.
15. Journal remains balanced and completed status rolls back if any posting fails.

## Explicit blockers

- No live refund schema/RPCs currently exist in the primary marketplace database.
- No authenticated test users or populated marketplace orders exist for end-to-end testing.
- Marketplace commission rate remains unapproved; do not invent or default one.
- External payment provider refund API is not integrated.
- Digital file entitlement revocation on refund must be implemented and tested before digital downloads are enabled.
- Frontend refund UI and seller debt statement are not implemented.

## Release decision

NOT READY. This document is a design artifact only. No database migration, production write, feature enablement, merge, or deployment is authorized by this draft.


## Verification notes from the follow-up audit

Read-only checks on 2026-12-21 confirmed:
- The current primary `apply_as_seller` signature exactly accepts the six fields now sent by the draft frontend: legal name, shop name, description, contact phone, business identifier type, and business identifier number. The allowed identifier types are trade_license, tin, vat_bin, dbid, ubid, and pra.
- Authenticated users can update only `profiles.display_name` and `profiles.phone`; they do not have column UPDATE privilege for `role`, `is_active`, `id`, or timestamps. This closes the obvious role-escalation path through the self-update policy.
- The seller payout request function locks the seller liability account row before computing the balance and active reservations. Refund completion must lock the same seller liability account rows in deterministic seller UUID order.
- Seller payout settlement requires the settling admin to differ from `approved_by`; payout settlement remains disabled in the frontend.
- Formula-only debt regression examples produced:
  - full refund after payout: debt 9,000 minor units, withdrawable 0;
  - 3,000 future earnings against 9,000 debt: debt 6,000, withdrawable 0;
  - 12,000 future earnings against 9,000 debt: withdrawable 3,000;
  - partial refund after payout with 3,000 future earnings: withdrawable 750.
- A five-minor-unit refund allocated across seller gross weights 100:200:300 produced 1:2:2, summing exactly to five. This was a formula test only, not a live refund transaction.
- The seller-application frontend changes were fetched back from the draft branch and the six-argument payload and required business-identifier form fields were verified.
- The GitHub main branch remains at its pre-draft commit; no merge or deployment occurred.
- No authenticated user, populated order, or live payment/refund transaction was created. No CI run was returned for the draft branch.

These checks are evidence for the design and draft source only. They do not make the marketplace release-ready.
