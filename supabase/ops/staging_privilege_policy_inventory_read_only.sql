-- READ-ONLY Staging privilege/policy inventory.
-- Safe to run with a read-only SQL session. No DDL/DML, grants, or mutations.
-- Run only after confirming the target is TakiyaHub-Staging.
with public_tables as (
  select c.oid, n.nspname as schema_name, c.relname as table_name,
         c.relrowsecurity as rls_enabled,
         c.relforcerowsecurity as rls_forced
  from pg_class c
  join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind in ('r','p')
),
roles(role_name) as (
  values ('anon'::text), ('authenticated'::text), ('service_role'::text)
),
privileges as (
  select t.schema_name, t.table_name, r.role_name,
         has_table_privilege(r.role_name, t.oid, 'SELECT') as can_select,
         has_table_privilege(r.role_name, t.oid, 'INSERT') as can_insert,
         has_table_privilege(r.role_name, t.oid, 'UPDATE') as can_update,
         has_table_privilege(r.role_name, t.oid, 'DELETE') as can_delete,
         t.rls_enabled, t.rls_forced
  from public_tables t cross join roles r
),
policy_matrix as (
  select schemaname as schema_name, tablename as table_name,
         coalesce(roles::text, '{PUBLIC}') as policy_roles,
         cmd, permissive, qual, with_check
  from pg_policies where schemaname='public'
)
select p.schema_name, p.table_name, p.role_name,
       p.can_select, p.can_insert, p.can_update, p.can_delete,
       p.rls_enabled, p.rls_forced,
       coalesce(jsonb_agg(jsonb_build_object(
         'roles', m.policy_roles, 'command', m.cmd,
         'permissive', m.permissive,
         'using', m.qual, 'with_check', m.with_check
       )) filter (where m.table_name is not null), '[]'::jsonb) as policies
from privileges p
left join policy_matrix m using (schema_name, table_name)
group by p.schema_name,p.table_name,p.role_name,p.can_select,p.can_insert,
         p.can_update,p.can_delete,p.rls_enabled,p.rls_forced
order by p.table_name, p.role_name;

-- Separate RPC execute inventory: identify which functions are callable by each role.
select n.nspname as schema_name, p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as identity_arguments,
       has_function_privilege('anon', p.oid, 'EXECUTE') as anon_execute,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute,
       has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role_execute,
       p.prosecdef as security_definer,
       coalesce(array_to_string(p.proconfig, ', '), '') as function_settings
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
order by p.proname, identity_arguments;
