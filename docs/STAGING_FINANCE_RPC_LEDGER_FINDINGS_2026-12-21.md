# TakiyaHub Staging Finance RPC and Ledger Findings (2026-12-21)

## Scope

Read-only review of live Supabase Staging project `gfayftyjrbpxnajxtcve`. Inspected the definitions and execute grants for payment, payout, refund, seller-commission, and digital-product RPCs; the current ledger account catalog; and row counts for the core finance tables. No database writes, grants, migrations, or provider actions were performed.

## Current data footprint

At the time of review, the following Staging tables each contained zero rows:

- `orders`
- `payments`
- `commissions`
- `payouts`
- `refunds`
- `journal_entries`
- `journal_lines`

This is a point-in-time count for these tables only. It does not establish that Auth users, Storage objects, logs, or other application data are empty.

## Critical finance findings

### 1. Approved payment does not recognize seller payable in the ledger

Live `admin_review_payment(p_payment_id, p_decision, p_reason)`:
- Requires a finance admin, checks submitted payment state, matching order total, evidence URI, and prevents a reviewer from reviewing their own customer order.
- On approval, marks payment approved, marks order paid, and inserts an approved row in `commissions`.
- It does **not** create a seller-payable liability account, a journal entry, or journal lines for the seller's net earnings.

The current live ledger account catalog contains only:
- `advertising_revenue`
- `cash_clearing`
- `refunds_payable`
- `seller_commission_reversal`
- `sponsored_promotion_revenue`

There is no seller-owned liability account in the inspected catalog. Therefore, the current approved commission rows are not backed by a seller payable balance in the double-entry ledger. The payout RPC calculates from commission rows instead of a ledger liability balance.

**Release impact:** seller earnings and payable balances cannot be independently reconciled through the general ledger. Do not treat an approved commission row as a posted seller liability.

### 2. Payout completion lacks distinct actor and settlement journal

Live `admin_review_payout`:
- Requires a finance admin and a proof URI for the paid decision.
- Writes the same `reviewed_by` actor for approval and paid transitions.
- Does not reject the case where the approver is also the person recording paid.
- Does not post a balanced journal for payout settlement.

The current function records a review event and a proof URI, but does not itself initiate a provider transfer. A proof URI is evidence supplied to the database, not proof that the payment provider has independently confirmed the transfer.

**Release impact:** retain payout feature-off until a forward-only migration adds separate approval and settlement actors, immutable history, provider-reference uniqueness/idempotency, and balanced payable-to-clearing journal posting. Provider transfer initiation/confirmation remains a separate integration.

### 3. Refund commission adjustment appears to overstate cumulative partial refunds

Live `admin_complete_refund` calculates the cumulative target commission reversal as:

`floor(original_commission * (previous_completed_refunds + current_refund) / captured_payment)`

It then inserts that cumulative target as the amount for the current refund into `commission_adjustments`. It does not subtract the prior adjustment total before inserting.

Example (illustrative arithmetic, not live data):
- Original commission: 1,000
- First refund: 20% of captured payment -> target reversal 200; adjustment row 200.
- Second refund: another 30% -> cumulative target reversal 500; current function inserts another 500.
- Summed adjustments become 700, although the correct cumulative reversal is 500.

This can overstate the commission reduction and understate seller payable after multiple partial refunds. The affiliate refund adjustment trigger uses a target-minus-prior approach, but the seller commission path in `admin_complete_refund` does not.

**Required correction:** compute `delta = greatest(cumulative_target - prior_adjustment_total, 0)`; insert and journal only that delta; preserve per-refund idempotency; cap cumulative adjustment at original commission; test partial-refund sequences in multiple orders, duplicate retries, rejected refunds, and final full refund.

### 4. Refund completion maker-checker is missing

Live `admin_review_refund` prevents the refund requester from approving their own request. Live `admin_complete_refund` checks finance-admin status and provider reference/proof/reason, but does not require the completion actor to differ from `refunds.approved_by`.

**Release impact:** a second finance actor must confirm completion. Preserve the actual approver and completer independently in the immutable event history.

### 5. Payout reservation includes paid amounts intentionally, but needs a matching ledger model

Live `request_seller_payout` subtracts payouts in requested/under_review/approved/processing/**paid** states from approved commission less adjustments. Including paid payouts prevents already-settled earnings from being requested again. However, because payout completion currently does not post a seller-liability settlement journal, the commission-derived calculation and ledger balances are not reconciled.

Do not remove paid payouts from the reservation calculation as a superficial fix. First implement a single authoritative seller-payable ledger and a consistent settlement posting model, then test concurrent payout requests and duplicate settlement references.

## RPC authorization notes

- Inspected SECURITY DEFINER functions have explicit fixed `search_path` configuration.
- The inspected finance/admin RPCs are executable by `authenticated` but perform role checks internally; this needs negative-path tests for anonymous, customer, seller, wrong-admin-role, inactive account, and self-approval cases.
- No inspected function in this finance subset was executable by `anon`.
- Do not blanket-revoke authenticated execution: some RPCs are intended authenticated application endpoints, and access must be decided per function.

## Required isolated tests before any live change

1. Payment approval creates a seller payable journal exactly once; duplicate approval or duplicate provider reference cannot double-credit.
2. Multi-seller order splits payable correctly and balanced journal totals equal captured amount.
3. Payout request reserves only available seller payable; concurrent requests cannot overspend.
4. Finance Admin A approves; Finance Admin A cannot mark paid; Finance Admin B can record externally confirmed transfer once.
5. Payout settlement debits seller liability and credits clearing; duplicate transfer reference/idempotency key cannot post twice.
6. Refund 20% then 30% reverses 50% total commission, not 70%; test 1-, 2-, 3-step partial refunds and rounding.
7. Rejected/failed refund does not change commission adjustment or journal.
8. Refund requester cannot approve; approver cannot complete; different authorized finance admin can complete with unique provider proof.
9. Full refund caps total seller commission reversal at original commission and handles already-paid seller proceeds according to an explicitly approved clawback/negative-balance policy.
10. All journal entries balance and are immutable; every failure path rolls back all partial writes.

## Decision

**Staging finance is not release-ready.** Keep payment approval, seller payout, refund completion, and digital delivery unavailable to real customers until the ledger-recognition gap, payout/refund maker-checker controls, cumulative refund adjustment bug, provider verification, and negative-path tests are addressed.

No live database changes or financial operations were performed in this review.
