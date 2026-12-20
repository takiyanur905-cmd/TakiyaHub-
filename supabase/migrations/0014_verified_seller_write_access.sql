-- Require verified seller status for seller-owned marketplace writes.
begin;

create or replace function public.is_approved_seller(p_user_id uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select p_user_id is not null
     and p_user_id = auth.uid()
     and exists (
       select 1 from public.seller_profiles sp
       join public.user_roles ur on ur.user_id=sp.user_id and ur.role='seller'
       where sp.user_id=p_user_id and sp.verification_status='approved'
     );
$$;

revoke all on function public.is_approved_seller(uuid) from public,anon;
grant execute on function public.is_approved_seller(uuid) to authenticated;

do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('digital_products','seller_id'),
      ('service_listings','seller_id'),
      ('classified_listings','seller_id'),
      ('physical_products','seller_id'),
      ('courses','instructor_id'),
      ('business_directory_entries','owner_id'),
      ('job_posts','employer_id'),
      ('events','organizer_id'),
      ('appointment_services','provider_id'),
      ('reseller_offers','reseller_id'),
      ('print_products','designer_id'),
      ('lead_forms','owner_id'),
      ('newsletters','publisher_id')
    ) as x(table_name,owner_column)
  loop
    execute format('drop policy if exists %I on public.%I',r.table_name||'_owner_insert',r.table_name);
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (%I = auth.uid() and public.is_approved_seller(auth.uid()))',
      r.table_name||'_owner_insert',r.table_name,r.owner_column
    );

    execute format('drop policy if exists %I on public.%I',r.table_name||'_owner_update',r.table_name);
    execute format(
      'create policy %I on public.%I for update to authenticated using (%I = auth.uid() and public.is_approved_seller(auth.uid())) with check (%I = auth.uid() and public.is_approved_seller(auth.uid()))',
      r.table_name||'_owner_update',r.table_name,r.owner_column,r.owner_column
    );
  end loop;
end;
$$;

commit;
