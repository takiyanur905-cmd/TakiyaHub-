# TakiyaHub refund frontend integration contract

**Status: Draft frontend wiring added; feature flag remains OFF until database Release Gate passes.** The refund schema and RPCs are Draft SQL and have not been applied to either Supabase project. The current frontend correctly states that refunds are not enabled. Do not expose mutation controls or call these RPCs until the database release gate passes.

## Existing frontend boundary

- Customer order history is rendered in `app.js` by `loadAccountActivity()` inside `#myOrders`.
- Admin order operations are rendered by `loadQueues()` inside `#adminOrders`.
- Current customer order cancellation is only for `pending_payment` via `cancel_unpaid_order`; this must remain separate from refund cancellation.
- Current admin panel explicitly states refunds are not enabled.
- Do not treat a paid/processing/completed order as refundable solely from its order status. The server RPC must verify customer ownership, BDT currency, payment record, and line-level refundable balance.

## RPC contract for a future UI

| User action | RPC | Arguments | Allowed status |
|---|---|---|---|
| Submit refund request | `request_order_refund` | `p_order_id`, `p_lines`, `p_reason`, `p_idempotency_key` | paid / processing / completed order with verified payment |
| Customer cancel | `customer_cancel_refund_request` | `p_refund_request_id`, `p_reason` | requested only |
| Admin approve/reject | `admin_review_refund_request` | `p_refund_request_id`, `p_action`, `p_admin_note` | requested only |
| Admin mark processing | `admin_mark_refund_processing` | `p_refund_request_id`, `p_admin_note` | approved only |
| Admin cancel | `admin_cancel_refund_request` | `p_refund_request_id`, `p_admin_reason` | approved only; operator must confirm provider settlement has not started |
| Admin mark provider failure | `admin_mark_refund_failed` | `p_refund_request_id`, `p_failure_reason` | processing only |
| Admin complete external refund | `admin_complete_refund_request` | `p_refund_request_id`, `p_provider_refund_reference`, `p_provider_proof_note` | processing only |

## Baseline refund policy decisions

- Refunds are available only for verified BDT payments; the server remains authoritative.
- Partial monetary refunds below an order-item's full line value retain that item's digital-file entitlement. A fully refunded line loses access; other separately purchased lines remain available.
- For quantity greater than one, entitlement is all-or-none at the order-item level. Partial-quantity refunds/download rights are not supported until quantity-aware refund tracking exists.
- This baseline preserves the existing runtime-test contract. It is a Draft product policy and must be disclosed in the customer UI before enabling live Refunds; it does not authorize applying the SQL or enabling the feature by itself.
- Refund settlement uses maker-checker: the administrator who approves a request cannot record its external settlement; a different active administrator must complete it. This mirrors the payout separation control.
- No automatic provider payout/refund is assumed. An admin records completion only after external provider settlement and evidence are independently checked.

## UI requirements

1. Customer order cards may show a **Refund request** action only for eligible paid, processing, or completed orders. Eligibility shown in the UI is advisory; the RPC remains authoritative.
2. Build refund line selections from that order's `order_items`, with each amount capped at the currently displayed line amount. Never accept a seller ID, commission, or seller-net value from the browser.
3. Generate a fresh opaque idempotency key for each intentional submission and retain it across retry of that same submission. A retry with a changed order/reason/line set must use a new key.
4. Customer refund history must be read from RLS-protected `refund_requests`, `refund_request_lines`, and `refund_events`. Escape all rendered values. Do not allow direct browser inserts/updates/deletes.
5. Customer cancellation control appears only for `requested`. Admin cancellation appears only for `approved`; show a strong confirmation that staff verified no provider settlement was initiated.
6. Admin queue must distinguish requested, approved, processing, completed, rejected, failed, and cancelled. Require a reason for reject/fail/cancel, and external reference plus proof for completion.
7. Refresh order/payment/refund status after every successful RPC. Never optimistically claim that money has been returned: completion means an administrator recorded externally confirmed settlement with reference/proof.
8. Keep digital file transfer disabled until the line-aware entitlement SQL and refund runtime tests pass. A completed partial refund must revoke only the refunded line's entitlement according to the approved policy.

## Release gates before frontend implementation is enabled

- Apply schema/RPC drafts only after separate explicit approval.
- Isolated PostgreSQL compile and runtime tests pass for every RPC and dependency.
- RLS confirms customer-only visibility and active-admin mutation checks.
- Race tests cover request-vs-request, cancellation-vs-approval, cancellation-vs-processing, completion-vs-completion, completion-vs-payout, and refund-vs-payment posting.
- Accounting tests prove balanced journals, cumulative commission reversals, Largest Remainder ties, and negative Seller Payable recovery after a seller has already withdrawn.
- Browser tests verify customer and admin flows with real isolated test accounts.
- No automatic payment provider or automatic seller payout is implied by these RPCs.

## Current state

Customer and admin UI surfaces plus RPC handlers are now wired in the Draft frontend behind `REFUND_UI_ENABLED = false`. They remain unavailable until the additive SQL is applied to an approved target and the full PostgreSQL Release Gate passes. No Supabase SQL was applied and no payment was moved. Browser verification with real isolated accounts remains outstanding.
