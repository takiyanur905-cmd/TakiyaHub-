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

-- 8) Seller payout lifecycle (use two independent authenticated seller sessions
--    and a dedicated staging database with seeded, verified payable ledger entries).
-- SELLER A: request an amount within accrued payable; expect one requested row.
-- SELLER A: request a second open payout concurrently from another session;
--           expect rejection (one-open-request constraint and account-row lock).
-- SELLER A: request above available payable; expect rejection.
-- SELLER A: cancel a requested payout; expect true and reservation released.
-- SELLER A: attempt to cancel an approved payout; expect false/no state change.
-- ADMIN: approve only a requested payout; repeated approval must fail.
-- ADMIN: reject only a requested payout; approved payout cannot be rejected.
-- ADMIN: mark_paid before approval or without a verified external transfer
--        reference must fail.
-- ADMIN: mark_paid after approval with a unique verified external reference;
--        expect exactly one balanced seller-payable-to-clearing journal.
-- ADMIN: reuse a transfer reference for another payout; expect unique constraint failure.
-- CUSTOMER/SELLER: direct INSERT/UPDATE/DELETE on seller_payout_requests must fail.
-- Verify seller A cannot read seller B's payout request or payable summary.
-- Verify the seller liability account is debited exactly once and the original
--        payment journal remains immutable.

select
  p.id,
  p.seller_id,
  p.amount_minor,
  p.currency,
  p.status,
  p.transfer_reference,
  p.reviewed_at,
  p.paid_at
from public.seller_payout_requests p
order by p.created_at desc
limit 25;

-- The following diagnostic is read-only; compare each paid payout to its
-- immutable journal using reference_type='seller_payout' and reference_id.
select
  t.reference_id as payout_request_id,
  count(e.id) as entry_count,
  coalesce(sum(e.debit_minor),0) as total_debit_minor,
  coalesce(sum(e.credit_minor),0) as total_credit_minor,
  coalesce(sum(e.debit_minor),0)=coalesce(sum(e.credit_minor),0) as balanced
from public.ledger_transactions t
left join public.ledger_entries e on e.transaction_id=t.id
where t.reference_type='seller_payout'
group by t.reference_id
order by t.reference_id;
