# PR #1 migration compatibility audit

**Audit date:** 2026-12-20  
**PR:** [#1 — TakiyaHub foundation](https://github.com/takiyanur905-cmd/TakiyaHub-/pull/1)  
**Status:** BLOCKED — do not merge or cherry-pick the PR's SQL migrations into `main` as-is.

## Scope

Compared PR #1 branch `foundation/core-platform` (19 migrations named
`0001`–`0019`) with the nine active marketplace migrations on `main`
(named `20261220000100`–`20261220000900`). This is a source-level
compatibility review only. No SQL was executed and no Supabase objects were
changed.

## Confirmed schema-generation conflicts

The two migration sets are not additive. They independently define the same
core table names with incompatible columns, enums, and workflows:

| Object | PR #1 generation | Current main generation | Risk |
|---|---|---|---|
| `profiles` | `id, display_name, phone`; roles live in separate `user_roles` | Adds `role account_role` and `is_active` to `profiles` | If PR #1's table is created first, main's `CREATE TABLE IF NOT EXISTS` will not add missing columns; later main functions/policies reference `profiles.role/is_active`. |
| `orders` | `seller_id`, `feature_key`, text status, `subtotal_paisa/total_paisa` | No seller/feature columns; enum status and `subtotal_minor/total_minor` | Existing table is not upgraded by `IF NOT EXISTS`; later functions expect columns and enum values that may not exist. |
| `ledger_accounts` | `account_code/account_name/account_type`, optional `owner_user_id` | `code/name/account_type`, later adds `seller_id` | Same table name but incompatible required columns and account-type vocabulary (`revenue` vs `income`). |
| Ledger journal | PR #1 uses `journal_entries/journal_lines` | Main uses `ledger_transactions/ledger_entries` | Separate ledger models; do not combine without a designed data and RPC migration. |
| Payments | PR #1 uses `payments` with submitted/approved/manual-review states | Main uses `payment_records` for provider-verified payments | Different trust boundary and lifecycle. |
| Seller workflow | PR #1 uses `seller_profiles` and role grants in `user_roles` | Main uses `seller_applications` and `profiles.role` | Approval, authorization and ownership flows are not interchangeable. |

The PR #1 migrations use `CREATE TABLE IF NOT EXISTS` for several shared
objects. That clause does not reconcile columns or constraints when a table
already exists. Applying one generation after the other can therefore leave a
partially compatible schema and cause later functions, policies, indexes or
triggers to fail.

## PR #1 security/financial review notes

- PR #1's later migrations `0010` and `0015` improve refund/payout
  idempotency and locking compared with earlier definitions. Preserve those
  improvements as review input, not as permission to deploy the old schema.
- Several admin RPCs are granted to the `authenticated` role, with the
  intended protection inside the function through role checks. These checks
  require actual customer/seller/admin JWT tests; static grants alone do not
  establish correct isolation.
- PR #1's manual-review payment model and main's provider-verified payment
  model are materially different. Do not enable payment posting or payout
  operations until the backend/provider trust boundary is independently
  reviewed.
- The campaign checkout migration creates `manual_review` payment records and
  approval-triggered journal activity. Treat it as a separate workflow requiring
  its own idempotency, state-transition and reconciliation tests.

## Recommended reconciliation path

1. Keep PR #1 Draft and keep its 19 migrations out of `main`.
2. Treat the current nine-migration `main` schema as the candidate marketplace
   baseline, subject to clean staging execution and role-based tests.
3. Review PR #1's frontend, API and 18 feature-domain ideas separately from its
   incompatible SQL generation. Port only selected code after adapting its data
   contracts to the current schema; do not copy the migrations wholesale.
4. If a PR #1 feature needs a database object not in the current baseline,
   design a new forward-only migration against the current schema and test it
   on a clean staging project.
5. Keep live Supabase game/demo-wallet data untouched. Do not apply marketplace
   migrations to that project until the owner confirms a safe project strategy.

## Release gate

This audit does not prove migration execution, RLS correctness, actual JWT
authorization, payment webhook verification, payout concurrency, browser
journeys, or production readiness. Those remain mandatory staging checks.
