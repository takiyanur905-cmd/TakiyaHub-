-- TakiyaHub security hardening: route sensitive writes through audited RPCs.
-- Apply after 202612200001_initial_marketplace.sql and 202612200002_admin_workflows.sql.

-- Seller applications: users may submit and read their own applications.
-- Admin decisions must go through admin_review_seller_application(), which
-- updates the profile role and writes an audit record atomically.
drop policy if exists seller_applications_admin_update on public.seller_applications;

-- Product moderation must go through admin_review_product() so decisions are audited.
-- Sellers retain the existing draft/rejected -> pending workflow.
drop policy if exists products_seller_update_draft on public.products;
create policy products_seller_update_draft on public.products
for update to authenticated
using (seller_id = auth.uid() and status in ('draft','rejected'))
with check (seller_id = auth.uid() and status in ('draft','pending','rejected'));

-- Ledger tables are read-only through direct authenticated table access.
-- A future payment/refund posting RPC must validate and insert balanced entries
-- atomically; no direct insert/update/delete policy is granted here.
drop policy if exists ledger_accounts_admin_only on public.ledger_accounts;
create policy ledger_accounts_admin_read on public.ledger_accounts
for select to authenticated using (public.is_admin());

drop policy if exists ledger_transactions_admin_only on public.ledger_transactions;
create policy ledger_transactions_admin_read on public.ledger_transactions
for select to authenticated using (public.is_admin());

drop policy if exists ledger_entries_admin_only on public.ledger_entries;
create policy ledger_entries_admin_read on public.ledger_entries
for select to authenticated using (public.is_admin());

-- Keep audit logs append-only from the client. Admins can read; no direct insert
-- policy is granted because trusted RPCs write audit records as their owner.
drop policy if exists audit_logs_admin_insert on public.audit_logs;

-- Explicitly revoke direct writes from API roles, even if broad grants exist.
revoke insert, update, delete, truncate, references, trigger
on public.seller_applications, public.products,
   public.ledger_accounts, public.ledger_transactions, public.ledger_entries,
   public.audit_logs
from anon, authenticated;

-- Re-grant only the user-facing writes that are intentionally supported by RLS.
grant insert on public.seller_applications to authenticated;
grant insert, update on public.products to authenticated;

-- Verification notes:
-- 1. Seller review RPC and product review RPC remain the only admin decision paths.
-- 2. No client role can directly post ledger entries or mutate audit logs.
-- 3. This migration does not create payment, refund, payout, or file-delivery APIs.
