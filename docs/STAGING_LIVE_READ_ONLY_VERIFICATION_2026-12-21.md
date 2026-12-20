# Staging Live Read-only Verification — 2026-12-21

## Scope and safety
Read-only catalog and row-count checks against Supabase project `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`). No DDL, DML, grants, RLS, function, Auth, Storage, payment, payout, or refund changes were made.

## Current live facts
- Project status: `ACTIVE_HEALTHY`; PostgreSQL 17.12.
- Public schema: 44 base tables.
- RLS enabled: 44/44 public tables.
- Public tables without RLS: 0.
- RLS-enabled public tables with no policy: exactly 4 — `journal_entries`, `journal_lines`, `ledger_accounts`, `user_roles`.
- SECURITY DEFINER functions callable by authenticated: 32.
- SECURITY DEFINER functions callable by anon: 0.
- Exact row counts checked:
  - `profiles`: 0
  - `user_roles`: 0
  - `seller_profiles`: 0
  - `orders`: 0
  - `payments`: 0
  - `payouts`: 0
  - `refunds`: 0
  - `journal_entries`: 0
  - `journal_lines`: 0
  - `ledger_accounts`: 5

## Seeded ledger account inventory
The five current ledger accounts are:
1. `advertising_revenue` — revenue
2. `cash_clearing` — asset
3. `refunds_payable` — liability
4. `seller_commission_reversal` — expense
5. `sponsored_promotion_revenue` — revenue

All five are active BDT accounts with no owner_user_id. **There is no seller-specific payable/liability account** in this live Staging seed set. This confirms the previously identified blocker: payment approval cannot yet be treated as recognizing an individual seller's payable, and a payout cannot be safely represented as settling that seller's liability.

## Interpretation
- RLS enabled with no policies is fail-closed for direct table access, assuming no privileged bypass; it is not evidence that the intended RPC workflow is correct. The four tables must remain protected while the RPC access path is tested.
- The 32 authenticated-callable SECURITY DEFINER functions are not automatically vulnerabilities. They require per-function identity/role/ownership and search_path review plus runtime tests under real least-privilege identities.
- Empty transactional tables mean this project currently has no orders, payments, payouts, refunds, or posted journal history in those tables. This does not establish that no relevant data exists in other systems or tables.
- The five seeded ledger accounts are insufficient for seller payable lifecycle. Do not simply insert a generic seller payable account: the accounting design must define per-seller ownership, earning recognition, refund reversals, payout settlement, journal balancing, idempotency, and reconciliation together.

## Next release work
1. Define a per-seller liability account model and uniqueness/ownership constraints.
2. Add isolated tests proving approved payment posts seller payable per seller and commission, including multi-seller order allocation.
3. Add isolated tests proving partial refunds reverse only the incremental cumulative commission delta.
4. Add payout settlement journal posting that debits the exact seller liability and credits clearing, with two-person actor separation and idempotency.
5. Test all above against the actual Staging schema generation in disposable PostgreSQL before proposing any live migration.
6. Keep production writes and payout settlement disabled until policy, schema, backup/rollback, and owner approval are complete.

## Release status
**Not production-ready.** This is a read-only live snapshot. No production migration or financial action was performed.
