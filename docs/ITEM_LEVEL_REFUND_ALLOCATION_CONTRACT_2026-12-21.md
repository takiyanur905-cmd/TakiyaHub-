# Item-level refund allocation contract — 2026-12-21

## Purpose and release boundary

This is the implementation contract for the next branch-only refund batch. It does not enable refunds, change the current refund RPC, or authorize a Live migration. Until the item-allocation RPC, accounting integration, runtime tests, and independent review are complete, mixed-order refund requests remain fail-closed and the customer Refund UI remains disabled.

## Request shape

The existing amount-only request is insufficient for a mixed cart: the database cannot know which item(s) the customer intends to return. Replace it only in a reviewed forward migration with an item-explicit request contract. The request must carry a non-empty list of unique `order_item_id` + positive `amount_minor` pairs. Reject duplicate item IDs, items from another order, non-positive amounts, and totals that do not exactly equal the request total.

Each item allocation is a durable child row of its refund request. Store the immutable item ID, seller ID snapshot, allocated amount, delivery type snapshot, and the eligibility class observed under lock. A unique key on (refund_request_id, order_item_id) prevents duplicate allocation. Do not accept caller-supplied seller IDs, product IDs, delivery type, or eligibility flags.

## Eligibility

- Standard allocation: each selected line must be within the inclusive 168-hour window and have no digital access grant and no service `started`/`completed` evidence. A completed service order is not standard-eligible.
- Exception allocation: selected lines with a digital access grant or service start/completion may be submitted only as an exception-review request. Admin must record a reasoned decision; this is never automatic approval.
- One request must not mix standard and exception-review lines. Customer may submit separate requests for different classes, subject to reserved-item caps.
- Unknown historical delivery snapshots fail closed.
- A selected line's cumulative completed + requested + approved allocation may not exceed its immutable line gross. Rejected requests release their reservations.
- Lock order remains payment → order → all order items in stable UUID order → refund request rows. Request, review, completion, service-event and access-grant paths must use compatible locks.

## Accounting

The initial owner-approved Marketplace commission is 0%, so original Seller NET per item equals its line gross. On completion, reverse exactly the requested item allocations, grouped by the immutable seller ID. The sum of seller adjustments must equal the external refund amount exactly; no other seller or ineligible item may subsidize it.

For future non-zero commission changes, do not infer line Seller NET from gross. Snapshot each item's Seller NET at payment recognition (or derive it from the immutable payment journal under lock) and allocate partial item refunds against that line's remaining Seller NET using cumulative targets and deterministic Largest Remainder, with item UUID as the final tie-break. Any commission change still requires fresh owner approval.

Refund completion continues to require the original verified BDT payment, balanced journal, external provider reference + proof, and a different Admin from the approver. Future negative Seller Payable must continue to offset future NET before payout.

## Required tests before relaxing fail-closed behavior

1. Mixed cart: refund one eligible service line while excluding a downloaded digital line; assert no adjustment against the excluded seller/item.
2. Mixed cart: refund one eligible digital line while excluding a started/completed service line.
3. Exception-only request is classified exception_review and cannot complete without two-admin reasoned review.
4. A single request cannot mix standard and exception lines.
5. Duplicate, foreign-order, unknown-snapshot, zero, negative, and over-line allocations fail atomically.
6. Multiple requested/approved/completed reservations cannot over-refund one line; rejected requests release the reserved amount.
7. Concurrent requests for the same item serialize and cannot exceed line gross.
8. Concurrent completion uses payment/order/item/request lock order and cannot double-reverse Seller NET.
9. Per-seller adjustment totals equal selected item allocations exactly; journal debits equal refund gross and journal remains balanced.
10. RLS denies customers access to other customers' allocation rows; anon has no access; browser cannot write allocation or ledger rows.
11. Digital grant and service-event writers cannot proceed after an active refund reservation; a new grant/event winning the lock first makes a standard request ineligible.
12. Browser UI exposes item selection and exact amount only after backend and release gates pass.

## Current status

The current implementation intentionally rejects mixed eligible/ineligible carts because its RPC accepts only a whole-order amount and its accounting reversal is order-wide. Do not remove that guard until the above item-explicit contract is implemented end-to-end and all disposable PostgreSQL/concurrency tests pass. This document is a design contract, not proof of implementation.
