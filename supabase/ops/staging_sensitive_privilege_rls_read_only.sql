-- Read-only privilege/RLS release blocker report for TakiyaHub-Staging.
-- Does not change grants, policies, rows, or schema.
-- Review returned rows; every row is a candidate for least-privilege review.

with sensitive(table_name) as (
  values
    ('orders'),('payments'),('commissions'),('commission_adjustments'),
    ('refunds'),('refund_reviews'),('payouts'),('payout_reviews'),
    ('profiles'),('seller_profiles'),('user_roles'),
    ('journal_entries'),('journal_lines'),('ledger_accounts'),
    ('digital_product_deliveries')
),
roles(role_name) as (
  values ('anon'::text),('authenticated'::text)
)
select s.table_name, r.role_name,
       has_table_privilege(r.role_name, c.oid, 'SELECT') as can_select,
       has_table_privilege(r.role_name, c.oid, 'INSERT') as can_insert,
       has_table_privilege(r.role_name, c.oid, 'UPDATE') as can_update,
       has_table_privilege(r.role_name, c.oid, 'DELETE') as can_delete,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced
from sensitive s
join pg_class c on c.relname=s.table_name
join pg_namespace n on n.oid=c.relnamespace and n.nspname='public'
cross join roles r
order by s.table_name,r.role_name;

-- Return every current policy for the sensitive tables for manual role/scope review.
select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where schemaname='public'
  and tablename in (
    'orders','payments','commissions','commission_adjustments',
    'refunds','refund_reviews','payouts','payout_reviews',
    'profiles','seller_profiles','user_roles',
    'journal_entries','journal_lines','ledger_accounts',
    'digital_product_deliveries'
  )
order by tablename,cmd,policyname;

-- SECURITY DEFINER function execution snapshot for finance endpoints.
select p.proname, pg_get_function_identity_arguments(p.oid) as args,
       has_function_privilege('anon',p.oid,'EXECUTE') as anon_execute,
       has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_execute,
       p.prosecdef as security_definer,
       coalesce(array_to_string(p.proconfig, ', '),'') as function_settings
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.proname in (
    'admin_complete_refund','admin_review_payment','admin_review_payout',
    'admin_review_refund','request_refund','request_seller_payout'
  )
order by p.proname;
