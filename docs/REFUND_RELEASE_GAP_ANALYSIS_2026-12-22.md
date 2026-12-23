# Refund release gap analysis — 2026-12-22

## Scope and safety

This is a source-only review of current Main and its review drafts. It does not enable refunds, select a commission rate, call a payment provider, post a journal, move money, or modify Supabase. No hosted database or deployment changes were made.

Reviewed sources:
- `supabase/ops/drafts/main_schema_refund_lifecycle_2026-12-21.sql`
- `supabase/ops/drafts/combined_delivery_refund_request_review_2026-12-21.sql`
- `supabase/ops/drafts/refund_item_allocation_schema_2026-12-21.sql`
- `supabase/ops/drafts/refund_item_allocation_request_rpc_2026-12-21.sql`
- `supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql`
- `supabase/ops/drafts/commission_and_refund_lifecycle_design.md`
- `supabase/migrations/20261222000100_account_lifecycle_controls.sql`
- `supabase/functions/process-account-deletion/index.ts`

## Confirmed release blockers

### 1. There is no single deployable Main refund migration

The Main-schema refund lifecycle draft creates refund header/events/seller-adjustment records and an amount-only request RPC. The item-allocation work is split into two further drafts:
- item allocation table and immutable guard;
- replacement item-level request RPC.

The combined delivery/refund review draft has a separate request/review flow and explicitly replaces completion with a fail-closed function that raises:
`Refund completion is disabled until item-level Seller NET reversal, maker-checker, and provider execution are independently released`.

These files are separate review drafts, not a single ordered migration. They must not be applied piecemeal to the hosted project.

### 2. The older Main completion draft conflicts with item-level Seller NET accounting

The older Main-schema `admin_complete_order_refund` computes seller reversals proportionally from original payment ledger shares using largest-remainder allocation. It is not item-level allocation.

The item-level contract requires completion to aggregate the selected request's immutable `refund_request_items` by seller and reverse exactly those item allocations. The combined draft's internal calculation helper does this aggregation, but the actual completion RPC is deliberately disabled.

Do not revive the older completion function as a shortcut: it would not satisfy the approved per-order-item refund contract for mixed carts.

### 3. Commission assumptions and the missing per-item Seller NET snapshot

The current Main migration `20261221080816_seller_net_payable_accounting.sql` explicitly enforces the initial zero-commission rule: `p_commission_minor` must equal the captured payment amount. It allocates that total Seller NET across sellers by seller gross using largest remainder, then records seller-level liability ledger credits. It does **not** persist a Seller NET amount on each `order_items` row or otherwise expose a durable per-item Seller NET allocation snapshot.

The design document says a future commission rate is not yet selected and payment posting remains blocked pending an owner-approved, versioned policy. The current migration is therefore evidence of the repository's initial zero-commission contract, not evidence that a future non-zero fee policy has been approved. The older Main refund draft assumes the same 0% model; the item-level draft also comments that item gross equals Seller NET under that assumption.

Seller-level ledger credits are not enough to settle a refund for one product in a mixed cart. The item-level refund contract requires the completion journal to reverse the actual Seller NET belonging to the specific refunded order item(s). A seller-level amount cannot be safely split after the fact if the historical item-level allocation and rounding rule were never stored.

Before implementing completion, add a deterministic per-item Seller NET snapshot at the authoritative payment-posting step, reconciled exactly to each seller's existing Seller NET ledger credit. The allocation must use integer minor units, a documented deterministic remainder rule, and immutable historical values. Refund completion must consume those snapshots rather than recompute from current policy or assume gross equals Seller NET. Do not guess a commission rate or silently change the current payment contract.

### 4. Staging refund completion cannot be transplanted into Main

The Staging completion draft targets a different schema and names: `refunds`, `payments`, `commissions`, `payouts`, `journal_entries`, and `journal_lines`. Main uses `refund_requests`, `payment_records`, `ledger_transactions`, and `ledger_entries`, with different column and account contracts.

The Staging draft is useful only as a behavioral reference for separation of duties, cumulative refund caps, pending-payout protection, and retry/idempotency tests. It is not a migration candidate for Main.

### 5. Provider settlement must remain separate from database accounting

The current Main drafts describe completion as recording an externally confirmed refund with provider reference and proof. No provider integration is implemented by these SQL drafts. The completion RPC must not imply that it sends a refund to a bank/MFS provider.

A future completion flow must accept trusted, independently verified settlement evidence, enforce unique provider references/idempotency, preserve requester/approver/completer attribution, and post exactly one balanced journal. Provider execution remains a separately authorized integration.

## Verified components that remain disabled/unverified

- The item-level request RPC validates positive, unique allocations, order ownership, item-level remaining value, standard/exception review class, and exact header/allocation total. Its concurrency design serializes requests by locking payment, order, and all order items in deterministic order.
- The review RPC validates request/item linkage and standard eligibility again, and records approval/rejection. It does not settle the refund.
- The allocation table is RLS-enabled and client read-only; browser roles have no direct write grant, and update/delete are blocked by an immutable trigger.
- The current combined draft's completion RPC is intentionally fail-closed.
- The account-deletion Edge Function exists and is called from the admin UI. Its source checks active Admin identity, cooling-off period, refund schema availability/open refunds, private file cleanup, Auth deletion, and retryable finalization. This is source evidence only; it is not proof that the function is deployed or works against the hosted project.
- Account lifecycle migration 017 and refund tables are absent from the selected hosted project based on the earlier read-only catalog inventory. No live change was made.

## Required implementation sequence

1. Establish one Main refund schema and migration chain; remove duplicate/contradictory definitions rather than layering them.
2. Identify and test the immutable per-item Seller NET amount recorded at order/payment time. If absent, add a backward-compatible snapshot design and migration tests before refund completion.
3. Integrate item allocation, request, review, and completion against the same table names, states, locks, and Main ledger schema.
4. Implement completion only after Seller NET per-item reconciliation, maker-checker, unique provider reference, exact-once balanced journal, pending payout reservation protection, and retry behavior are covered.
5. Add database integration tests for multi-seller mixed carts, multiple partial refunds on one item, cross-item refunds, duplicate/concurrent requests, duplicate completion, approval/completion separation, seller debt after prior payout, and future NET offset.
6. Keep refund UI disabled until all gates pass and an independently verified provider settlement process exists.
7. Keep hosted rollout separate: backup/restore evidence, reviewed migration plan, and explicit approval are required before any Live DDL or deployment.

## Decision

**Refund release remains blocked.** The safe next engineering task is to establish the per-item Seller NET snapshot and reconcile the Main draft chain around it. Do not apply any draft to the selected hosted Supabase project, do not enable the refund UI, and do not perform provider or money operations.
