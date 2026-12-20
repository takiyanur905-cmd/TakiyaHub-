-- TakiyaHub first-admin bootstrap TEMPLATE.
-- Replace the all-zero UUID with the EXACT UUID copied from Supabase Authentication > Users.
-- Independently verify the account identity before running. Run ONCE after both migrations.
-- Never place this operation in browser code or expose a service_role key.

begin;
do $$
declare
  v_admin_id uuid := '00000000-0000-0000-0000-000000000000';
  v_auth_count integer;
  v_profile_count integer;
begin
  if v_admin_id = '00000000-0000-0000-0000-000000000000' then
    raise exception 'Replace the placeholder UUID before running this template';
  end if;
  select count(*) into v_auth_count from auth.users where id = v_admin_id;
  if v_auth_count <> 1 then raise exception 'UUID must identify exactly one Auth user'; end if;
  select count(*) into v_profile_count from public.profiles where id = v_admin_id;
  if v_profile_count <> 1 then raise exception 'Expected exactly one profile row'; end if;
  update public.profiles set role='admin',is_active=true,updated_at=now() where id=v_admin_id;
  if not found then raise exception 'Admin profile update failed'; end if;
end $$;

-- Replace the UUID here too; inspect the exact email and role before committing.
select u.id,u.email,p.role,p.is_active
from auth.users u join public.profiles p on p.id=u.id
where u.id='00000000-0000-0000-0000-000000000000';
-- If anything is unexpected, ROLLBACK instead of COMMIT.
commit;
