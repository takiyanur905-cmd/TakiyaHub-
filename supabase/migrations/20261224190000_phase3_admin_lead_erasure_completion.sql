-- Admin-reviewed completion of a submitter's business-lead erasure request.
-- Preserve non-identifying consent/audit metadata; redact contact data and unlink submitter.
begin;

alter table public.business_leads
  drop constraint if exists business_leads_status_check;
alter table public.business_leads
  add constraint business_leads_status_check
  check (status in ('new','contacted','qualified','closed','spam','erasure_requested','erasure_completed'));

-- Once a submitter asks for erasure, the business owner immediately loses
-- access to the lead PII; only the submitter and Admin can see the pending request.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin()
  or submitter_id=(select auth.uid())
  or (
    status <> 'erasure_requested'
    and exists(
      select 1 from public.business_directory_listings b
      where b.id=business_listing_id and b.owner_id=(select auth.uid())
    )
  )
);

drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated
using (
  public.is_admin()
  or submitter_id=(select auth.uid())
  or (
    status <> 'erasure_requested'
    and exists(
      select 1 from public.business_directory_listings b
      where b.id=business_listing_id and b.owner_id=(select auth.uid())
    )
  )
)
with check (
  public.is_admin()
  or (submitter_id=(select auth.uid()) and status='erasure_requested')
  or (
    status <> 'erasure_requested'
    and exists(
      select 1 from public.business_directory_listings b
      where b.id=business_listing_id and b.owner_id=(select auth.uid())
    )
  )
);

create or replace function public.admin_complete_business_lead_erasure(p_lead_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare v_status text;
begin
  if auth.uid() is null or not public.is_admin() then
    raise insufficient_privilege using message = 'Admin permission required';
  end if;
  if p_lead_id is null then
    raise exception 'Lead ID is required';
  end if;

  select status into v_status
    from public.business_leads
    where id=p_lead_id
    for update;

  if not found or v_status <> 'erasure_requested' then
    raise exception 'Pending lead erasure request not found';
  end if;

  update public.business_leads
     set submitter_id=null,
         contact_name='তথ্য মুছে ফেলা হয়েছে',
         contact_email='deleted@redacted.invalid',
         contact_phone=null,
         message='Lead content removed after approved erasure request.',
         status='erasure_completed',
         updated_at=now()
   where id=p_lead_id;
end
$$;

revoke all on function public.admin_complete_business_lead_erasure(uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_complete_business_lead_erasure(uuid) to authenticated;

commit;
