-- Create a customer profile and base role whenever Supabase Auth creates an account.
-- This keeps sign-up, profile visibility and role lookup in sync without client-side privilege.
begin;

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_display_name text;
begin
  v_display_name := nullif(trim(coalesce(new.raw_user_meta_data->>'display_name','')), '');

  insert into public.profiles(id, display_name)
  values(new.id, v_display_name)
  on conflict(id) do nothing;

  insert into public.user_roles(user_id, role)
  values(new.id, 'customer')
  on conflict(user_id, role) do nothing;

  return new;
end;
$$;

revoke all on function public.handle_new_auth_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_takiyahub on auth.users;
create trigger on_auth_user_created_takiyahub
after insert on auth.users
for each row execute function public.handle_new_auth_user();

-- Backfill existing accounts safely; never overwrite existing profile or role data.
insert into public.profiles(id, display_name)
select u.id, nullif(trim(coalesce(u.raw_user_meta_data->>'display_name','')), '')
from auth.users u
on conflict(id) do nothing;

insert into public.user_roles(user_id, role)
select u.id, 'customer'
from auth.users u
where not exists (
  select 1 from public.user_roles r where r.user_id = u.id
)
on conflict(user_id, role) do nothing;

commit;
