# Seller payout source-to-live reconciliation — 2026-12-20

## Scope
Read-only comparison of the committed main-branch payout migration with the connected TakiyaHub-Staging database. No database changes, payment actions, or credential changes were performed.

## Finding: two incompatible payout implementations exist

### Main branch migration
Source: `supabase/migrations/20261220000900_seller_payout_requests.sql`

The committed main migration defines:
- `seller_payout_requests` and `ledger_transactions` / `ledger_entries`.
- RPCs `request_seller_payout(bigint,text)`, `cancel_seller_payout_request(uuid)`, and `admin_review_seller_payout(uuid,text,text,text)`.
- Currency is BDT with `amount_minor`.
- The paid action records a transfer reference and posts a balanced seller-liability/payment-clearing ledger transaction inside the RPC.
- The migration comment explicitly says it records a payout only after an administrator independently confirms an external transfer; it does not initiate a transfer or call a payment API.

### Connected staging database
Live catalog/source inspection shows a different model:
- Tables/RPCs use `payouts`, `payout_reviews`, `commissions`, `commission_adjustments`, and `journal_entries` / `journal_lines`.
- RPC signatures are `request_seller_payout(bigint,text,text,text)` and `admin_review_payout(uuid,text,text,text)`.
- Currency is represented in paisa (`amount_paisa`).
- Seller request logic uses an idempotency key, advisory lock, per-seller row lock, approved seller verification, approved commissions, refund adjustments, and reserved payout totals.
- The live `admin_review_payout` can approve and mark paid through the same finance-admin identity; it requires a proof URI for paid, but does not enforce separate approver/settler identities.
- `post_journal_entry` is a separate SECURITY DEFINER function with execution restricted to service_role in the inspected ACL. The live payout review function does not call it, so automatic payout-to-journal posting is not established by this RPC.

## Release decision
**Do not apply the main-branch payout migration to the existing staging database, and do not merge/deploy either payout implementation as if they were interchangeable.** The table names, RPC signatures, money units, and ledger models differ. A direct overlay risks duplicate financial systems and incorrect balances.

The existing draft two-person-review patch targets the live `payouts` model, not the main migration's `seller_payout_requests` model. It remains a draft and must not be applied until its exact live definition, ACLs, audit behavior, and two-finance-user tests are reviewed.

## Next safe engineering steps
1. Choose one canonical payout schema for the product and document the decision.
2. If staging's `payouts` model is retained, port only the reviewed two-person separation-of-duties rule to that exact model, after a separate review of journal settlement and idempotent retries.
3. If main's `seller_payout_requests` model is retained, test its ledger posting, role checks, self-review restrictions, concurrent request locking, and transfer-reference uniqueness on an isolated database before use.
4. Reconcile frontend/API contracts to the chosen schema; do not expose payout actions while contracts remain split.
5. Create controlled test identities only through an approved secure route. No test identities currently exist in staging, so authenticated runtime verification remains blocked.

## Explicitly not done
- No SQL migration or function was applied.
- No production database was changed.
- No seller payout, customer payment, bKash/Rocket/Nagad transfer, or provider integration was configured or attempted.
- No paid service or new external access was added.
