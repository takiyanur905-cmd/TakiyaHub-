-- Admin-reviewed completion of a submitter's business-lead erasure request.
-- Preserve non-identifying consent/audit metadata; redact contact data and unlink submitter.
begin;

alter table public.business_leads
  drop constraint if exists business_leads_status_check;
alter table public.business_leads
  add constraint business_leads_status_check
  check (status in ('new','contacted','qualified','closed','spam','erasure_requested','erasure_completed'));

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
