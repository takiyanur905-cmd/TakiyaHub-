-- Constrain employer/business-owner workflow updates to legitimate operational states.
-- Authenticated clients can update status only; this trigger prevents them from
-- assigning states that imply applicant withdrawal or an erasure request.
begin;

create or replace function public.phase3_guard_workflow_status_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' and not public.is_admin() then
    if tg_table_name = 'job_applications'
       and new.status not in ('reviewing','shortlisted','rejected') then
      raise insufficient_privilege
        using message = 'Employers may only set reviewing, shortlisted, or rejected application states';
    end if;

    if tg_table_name = 'business_leads' then
      if new.submitter_id = (select auth.uid()) then
        if new.status <> 'erasure_requested' then
          raise insufficient_privilege
            using message = 'Lead submitters may only request erasure of their own lead';
        end if;
      elsif new.status not in ('contacted','qualified','closed','spam') then
        raise insufficient_privilege
          using message = 'Business owners may not set submitter-only lead states';
      end if;
    end if;
  end if;

  return new;
end
$$;

revoke all on function public.phase3_guard_workflow_status_update() from public,anon,authenticated,service_role;

drop trigger if exists phase3_guard_job_application_status on public.job_applications;
create trigger phase3_guard_job_application_status
before update of status on public.job_applications
for each row execute function public.phase3_guard_workflow_status_update();

drop trigger if exists phase3_guard_business_lead_status on public.business_leads;
create trigger phase3_guard_business_lead_status
before update of status on public.business_leads
for each row execute function public.phase3_guard_workflow_status_update();

-- Permit a lead submitter to request erasure of their own record, but no
-- operational status changes. The trigger above enforces actor-specific states.
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated
using (
  public.is_admin()
  or submitter_id=(select auth.uid())
  or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid())
  )
)
with check (
  public.is_admin()
  or (submitter_id=(select auth.uid()) and status='erasure_requested')
  or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid())
  )
);

commit;
