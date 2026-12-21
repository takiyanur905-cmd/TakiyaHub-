-- Disposable PostgreSQL regression for future public SECURITY DEFINER function defaults.
-- This intentionally creates the unsafe Supabase-admin-style default ACL, proves the
-- catalog detector sees browser EXECUTE grants, then revokes them and proves the
-- secure post-remediation state. Never run against a hosted database.
\set ON_ERROR_STOP on

do $$
begin
  if not exists (select 1 from pg_roles where rolname='supabase_admin') then
    create role supabase_admin superuser nologin;
  else
    raise exception 'supabase_admin fixture role already exists; refusing to alter shared fixture';
  end if;
end
$$;

alter default privileges for role supabase_admin in schema public
  grant execute on functions to anon, authenticated, service_role;

do $$
declare
  v_admin oid;
  v_anon oid;
  v_authenticated oid;
begin
  select oid into v_admin from pg_roles where rolname='supabase_admin';
  select oid into v_anon from pg_roles where rolname='anon';
  select oid into v_authenticated from pg_roles where rolname='authenticated';

  if not exists (
    select 1
      from pg_default_acl d
      cross join lateral aclexplode(d.defaclacl) a
     where d.defaclrole=v_admin
       and d.defaclnamespace='public'::regnamespace
       and d.defaclobjtype='f'
       and a.grantee in (v_anon,v_authenticated)
       and a.privilege_type='EXECUTE'
  ) then
    raise exception 'Default-ACL detector fixture did not expose browser EXECUTE grants';
  end if;
end
$$;

alter default privileges for role supabase_admin in schema public
  revoke execute on functions from anon, authenticated, service_role;

do $$
declare
  v_admin oid;
  v_anon oid;
  v_authenticated oid;
begin
  select oid into v_admin from pg_roles where rolname='supabase_admin';
  select oid into v_anon from pg_roles where rolname='anon';
  select oid into v_authenticated from pg_roles where rolname='authenticated';

  if exists (
    select 1
      from pg_default_acl d
      cross join lateral aclexplode(d.defaclacl) a
     where d.defaclrole=v_admin
       and d.defaclnamespace='public'::regnamespace
       and d.defaclobjtype='f'
       and a.grantee in (v_anon,v_authenticated)
       and a.privilege_type='EXECUTE'
  ) then
    raise exception 'Browser EXECUTE remains in the corrected default function ACL';
  end if;
end
$$;

drop owned by supabase_admin;
drop role supabase_admin;

select 'Future public function default ACL regression passed' as result;
