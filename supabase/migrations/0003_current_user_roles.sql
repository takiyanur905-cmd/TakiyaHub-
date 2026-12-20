-- Safe role introspection for the signed-in user. No client-side role grants.
begin;
create or replace function public.current_user_roles()
returns setof text
language sql stable security definer
set search_path = public
as $$
  select r.role from public.user_roles r where r.user_id = auth.uid();
$$;
revoke all on function public.current_user_roles() from public, anon;
grant execute on function public.current_user_roles() to authenticated, service_role;
commit;
