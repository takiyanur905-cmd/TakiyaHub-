# TakiyaHub-Staging security review — 2026-12-21

## Scope and safety

Read-only inspection of Supabase project `gfayftyjrbpxnajxtcve` (TakiyaHub-Staging), PostgreSQL 17.12. No SQL DDL/DML, grants, policies, migrations, Auth users, payment actions, or live configuration were changed.

This report describes the current Staging schema only. Staging is not the canonical deployment target: it remains incompatible with the GitHub main-branch Marketplace contract.

## Confirmed positive controls

- All inspected public tables have RLS enabled.
- All SECURITY DEFINER functions returned by the catalog inspection have an explicit function-level `search_path` setting (empty or empty plus `pg_temp`). The linter separately reports 32 of these as executable by `authenticated`.
- None of the inspected SECURITY DEFINER functions is executable by `anon`.
- The four tables reported by the linter as RLS-enabled with no policies — `journal_entries`, `journal_lines`, `ledger_accounts`, and `user_roles` — also have no direct SELECT/INSERT/UPDATE/DELETE privilege for `authenticated` or `anon`. This appears intentionally closed rather than an exposure.
- The digital delivery table has an authenticated SELECT policy limited to the customer or seller participants; direct authenticated writes are not granted.
- `list_published_digital_products()` is callable by authenticated users and returns only published products while the feature is enabled. It has no `auth.uid()` check, but `anon` cannot execute it; this appears to be a signed-in catalog endpoint, not an administrative endpoint.

## Findings requiring remediation before activation

### High — payout maker/checker is not enforced in the live Staging RPC

Live `public.admin_review_payout(uuid,text,text,text)` checks that the caller is a finance admin, prevents the seller from approving their own payout, locks the payout row, and requires an approved/processing state plus proof before marking paid. However, it does not compare the current actor with the actor who approved the payout. The same finance admin can approve and then mark the payout paid. The review history is not a substitute for an enforced distinct-actor check.

**Required:** replace with a forward-only, tested RPC that stores separate approval and settlement actors and rejects same-actor settlement. Keep payout settlement disabled until this is applied and verified on the selected canonical database.

### High — refund maker/checker is not enforced in the live Staging RPC

Live `public.admin_review_refund(uuid,text,text)` rejects approval by the refund requester, but `public.admin_complete_refund(uuid,text,text,text)` checks only finance-admin status and refund state. It does not require the completion actor to differ from `refunds.approved_by`. The same finance admin can approve and complete a refund.

**Required:** add a separate completion actor and enforce a different finance admin for provider-confirmed completion. Also require provider proof/reference validation and idempotent journal completion. Keep refund completion disabled until verified.

### Medium — SECURITY DEFINER linter warnings need per-function disposition

The Supabase security linter reports 32 SECURITY DEFINER functions executable by `authenticated`. Catalog inspection confirms no `anon` execution and explicit search paths. Many are expected user/admin RPCs with `auth.uid()` and role/ownership checks; blanket revocation would break legitimate workflows. Still, each endpoint needs an authorization and negative-path test.

Priority review set:
- Administrative: `admin_review_payout`, `admin_review_refund`, `admin_complete_refund`, `admin_set_user_role`, `admin_review_payment`, `admin_moderate_listing`, and the admin queue/reconciliation functions.
- Seller/customer: `request_seller_payout`, `request_refund`, `create_digital_product_order`, `seller_deliver_digital_product`, `submit_campaign_manual_payment`, `submit_seller_application`.
- Affiliate: `create_affiliate_click`, `attribute_affiliate_order`, `affiliate_commission_statement`.

**Required:** maintain an explicit allowlist with reason, caller role, ownership boundary, and negative tests for each RPC. Revoke only functions proven unnecessary for client execution.

### Low / informational — no-policy finance tables

The linter reports no RLS policies for `journal_entries`, `journal_lines`, `ledger_accounts`, and `user_roles`. Direct privileges for `anon` and `authenticated` are absent, so these tables are currently closed to direct client access. Preserve this boundary; access should remain through narrowly scoped, audited RPCs.

## Schema reconciliation reminder

Staging remains a different schema generation from GitHub main:
- Staging `payouts` vs main `seller_payout_requests`.
- Staging `digital_products` vs main `products`.
- Staging `journal_entries/journal_lines` vs main `ledger_transactions/ledger_entries`.
- Staging uses `*_paisa`; main uses `*_minor`.

Do not point the main frontend at Staging or apply main migrations to Staging as-is. Reconcile on a dedicated, approved database first.

## Release decision

**NOT READY TO ACTIVATE.** This review is evidence collection only. No live changes were made. Payout settlement, refunds, and digital file transfer must remain fail-closed until canonical schema selection, maker/checker fixes, RPC negative-path tests, Auth/browser checks, and provider integration are complete.
