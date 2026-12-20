-- TakiyaHub staging verification checklist (run manually with separate test accounts).
-- This is a checklist, not an automated test suite. Never use real customer funds.

-- 1) Auth/profile bootstrap
-- Create a fresh Auth user through Supabase Auth.
-- Expect exactly one profiles row with role='customer' and is_active=true.
select id, role, is_active from public.profiles order by created_at desc limit 10;

-- 2) Privilege boundary inspection
select routine_schema, routine_name, grantee, privilege_type
from information_schema.routine_privileges
where routine_schema='public'
  and routine_name in ('apply_as_seller','review_seller_application','review_product_listing','is_admin','ledger_transaction_is_balanced','admin_advance_order','get_seller_order_items')
order by routine_name, grantee, privilege_type;

-- 3) Table grants and RLS flags
select c.relname, c.relrowsecurity, c.relforcerowsecurity
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public'
  and c.relname in ('profiles','seller_applications','products','orders','order_items','ledger_accounts','ledger_transactions','ledger_entries','order_status_events')
order by c.relname;

select grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema='public'
  and table_name in ('profiles','seller_applications','products','orders','order_items','ledger_accounts','ledger_transactions','ledger_entries')
order by table_name, grantee, privilege_type;

-- 4) Functional tests requiring authenticated sessions:
-- CUSTOMER: apply_as_seller with valid fields succeeds once; duplicate pending request fails.
-- CUSTOMER: direct profile role/is_active update fails.
-- CUSTOMER: insert a product row fails.
-- SELLER: product insert as draft/pending_review succeeds; published insert fails.
-- SELLER: changing own listing to published fails.
-- ADMIN: review_seller_application approves/rejects only pending rows.
-- ADMIN: review_product_listing approves/rejects only pending_review rows.
-- CUSTOMER/SELLER: cannot read ledger tables or call ledger_transaction_is_balanced.
-- ANON: can read published products only; cannot call authenticated RPCs.
-- 5) Verify every test with the actual JWT role and user id. Do not impersonate by
-- editing database rows. Bootstrap the first admin only through a separately reviewed,
-- one-time SQL Editor operation after confirming the exact Auth UUID.

-- 6) Order status audit table: RLS must be enabled; only admins may read.
select c.relname,c.relrowsecurity
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname='order_status_events';
select policyname,cmd,roles,qual
from pg_policies
where schemaname='public' and tablename='order_status_events';

-- 7) First-admin bootstrap template must be edited with exact Auth UUID and email,
--    and must refuse to run if an active admin already exists.
