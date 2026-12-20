-- TakiyaHub first-admin bootstrap template (one-time, fail-closed).
-- Apply all migrations 001 through 009 first, in filename order.
-- Run this in Supabase SQL Editor using the project database owner role.
-- Replace BOTH placeholders with values copied directly from Supabase Auth > Users.
-- Verify the UUID and email belong to the intended owner before running.
-- Never use a browser key or expose service_role credentials.

begin;
do $$
declare
  v_admin_id uuid := '00000000-0000-0000-0000-000000000000';
  v_expected_email text := 'REPLACE_WITH_EXACT_AUTH_EMAIL';
  v_actual_email text;
  v_profile_role public.account_role;
  v_profile_count integer;
  v_existing_admin_count integer;
begin
  if current_user not in ('postgres','supabase_admin') then
    raise exception 'Run first-admin bootstrap only as a trusted database administrator';
  end if;
  if v_admin_id = '00000000-0000-0000-0000-000000000000'
     or v_expected_email = 'REPLACE_WITH_EXACT_AUTH_EMAIL' then
    raise exception 'Replace both admin identity placeholders before running';
  end if;

  select lower(email) into v_actual_email from auth.users where id=v_admin_id;
  if not found or v_actual_email is distinct from lower(trim(v_expected_email)) then
    raise exception 'Auth UUID and expected email do not match';
  end if;

  select count(*),max(role::text)::public.account_role
    into v_profile_count,v_profile_role
  from public.profiles where id=v_admin_id;
  if v_profile_count <> 1 then
    raise exception 'Expected exactly one profile for the selected Auth user';
  end if;
  if v_profile_role <> 'customer' then
    raise exception 'Selected account is not a customer; refusing bootstrap';
  end if;

  select count(*) into v_existing_admin_count
  from public.profiles where role='admin' and is_active=true;
  if v_existing_admin_count <> 0 then
    raise exception 'An active admin already exists; refusing first-admin bootstrap';
  end if;

  update public.profiles
  set role='admin',is_active=true,updated_at=now()
  where id=v_admin_id and role='customer';
  if not found then raise exception 'Admin profile update failed'; end if;
end $$;
commit;

-- Verify separately after commit:
-- select u.id,u.email,p.role,p.is_active
-- from auth.users u join public.profiles p on p.id=u.id
-- where u.id='REPLACE_WITH_EXACT_UUID';
