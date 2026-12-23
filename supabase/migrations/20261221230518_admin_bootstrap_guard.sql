-- TakiyaHub privileged first-admin bootstrap compatibility.
-- Apply after migrations 001-005. Only trusted database administrator roles
-- may perform the one-time role bootstrap outside an authenticated admin session.
create or replace function public.guard_profile_update()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if new.role is distinct from old.role or new.is_active is distinct from old.is_active then
    if current_user not in ('postgres','supabase_admin') and not public.is_admin() then
      raise exception 'Role and account status are admin controlled';
    end if;
  end if;
  return new;
end $$;
