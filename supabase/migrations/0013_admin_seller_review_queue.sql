-- Admin queue for reviewing seller applications without granting broad table access.
begin;

create or replace function public.admin_list_seller_applications(
  p_status text default 'pending',
  p_limit integer default 50,
  p_offset integer default 0
)
returns table(
  user_id uuid,
  business_name text,
  display_name text,
  phone text,
  verification_status text,
  submitted_at timestamptz,
  verified_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null
     or not public.has_any_role(array['super_admin','seller_admin']) then
    raise exception 'seller administrator required';
  end if;

  if p_status not in ('all','pending','approved','rejected','suspended') then
    raise exception 'invalid seller status filter';
  end if;

  return query
  select sp.user_id,sp.business_name,p.display_name,p.phone,
         sp.verification_status,sp.created_at,sp.verified_at
  from public.seller_profiles sp
  left join public.profiles p on p.id=sp.user_id
  where p_status='all' or sp.verification_status=p_status
  order by case when sp.verification_status='pending' then 0 else 1 end,
           sp.created_at asc
  limit greatest(1,least(coalesce(p_limit,50),100))
  offset greatest(coalesce(p_offset,0),0);
end;
$$;

revoke all on function public.admin_list_seller_applications(text,integer,integer) from public,anon;
grant execute on function public.admin_list_seller_applications(text,integer,integer) to authenticated;

commit;
