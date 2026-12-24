-- Append-only, non-PII audit trail for submitter-requested business-lead erasure.
-- The lead UUID is retained for audit correlation; no contact data is copied here.
begin;

create table if not exists public.business_lead_erasure_events (
  id uuid primary key default gen_random_uuid(),
  business_lead_id uuid not null,
  event_type text not null check (event_type in ('erasure_requested','erasure_completed')),
  -- Keep the actor UUID as historical attribution after profile deletion; no FK mutation.
  actor_id uuid not null,
  occurred_at timestamptz not null default clock_timestamp(),
  unique (business_lead_id,event_type)
);

create index if not exists business_lead_erasure_events_actor_idx
  on public.business_lead_erasure_events(actor_id,occurred_at desc);

alter table public.business_lead_erasure_events enable row level security;
revoke all on public.business_lead_erasure_events from public,anon,authenticated,service_role;

-- Reject row mutation even if a future privileged application path gains table access.
create or replace function public.phase3_reject_business_lead_erasure_event_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise insufficient_privilege using message = 'Lead erasure audit events are append-only';
end
$$;

revoke all on function public.phase3_reject_business_lead_erasure_event_mutation()
  from public,anon,authenticated,service_role;

drop trigger if exists phase3_business_lead_erasure_events_immutable on public.business_lead_erasure_events;
create trigger phase3_business_lead_erasure_events_immutable
before update or delete on public.business_lead_erasure_events
for each row execute function public.phase3_reject_business_lead_erasure_event_mutation();

-- TRUNCATE is statement-level and is not covered by row UPDATE/DELETE triggers.
drop trigger if exists phase3_business_lead_erasure_events_no_truncate on public.business_lead_erasure_events;
create trigger phase3_business_lead_erasure_events_no_truncate
before truncate on public.business_lead_erasure_events
for each statement execute function public.phase3_reject_business_lead_erasure_event_mutation();

create or replace function public.phase3_record_business_lead_erasure_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from new.status
     and new.status in ('erasure_requested','erasure_completed') then
    if auth.uid() is null then
      raise insufficient_privilege using message = 'Authenticated actor required for lead erasure audit';
    end if;
    insert into public.business_lead_erasure_events(
      business_lead_id,event_type,actor_id
    ) values (
      new.id,new.status,auth.uid()
    );
  end if;
  return new;
end
$$;

revoke all on function public.phase3_record_business_lead_erasure_event()
  from public,anon,authenticated,service_role;

drop trigger if exists phase3_record_business_lead_erasure_event on public.business_leads;
create trigger phase3_record_business_lead_erasure_event
after update of status on public.business_leads
for each row execute function public.phase3_record_business_lead_erasure_event();

commit;
