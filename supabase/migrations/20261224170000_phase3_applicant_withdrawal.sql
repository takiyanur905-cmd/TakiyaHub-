-- Allow an applicant to withdraw only their own job application.
-- Employers retain the narrower operational status set; administrators remain governed by is_admin().
begin;

create or replace function public.phase3_guard_workflow_status_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' and not public.is_admin() then
    if tg_table_name = 'job_applications' then
      if new.applicant_id = (select auth.uid()) then
        if new.status <> 'withdrawn' or old.status not in ('submitted','reviewing','shortlisted') then
          raise insufficient_privilege
            using message = 'Applicants may only withdraw their own applications';
        end if;
      elsif new.status not in ('reviewing','shortlisted','rejected') then
        raise insufficient_privilege
          using message = 'Employers may only set reviewing, shortlisted, or rejected application states';
      end if;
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

-- RLS policies are permissive and combine with OR: this adds only an own-row
-- applicant path; column grants still restrict the applicant to status.
drop policy if exists job_applications_applicant_withdraw on public.job_applications;
create policy job_applications_applicant_withdraw on public.job_applications
for update to authenticated
using (applicant_id=(select auth.uid()))
with check (applicant_id=(select auth.uid()));

commit;
