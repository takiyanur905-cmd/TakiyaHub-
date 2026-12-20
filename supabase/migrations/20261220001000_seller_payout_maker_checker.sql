-- TakiyaHub main-schema payout maker-checker hardening.
-- Target: migrations 001–009 (BDT minor-unit schema).
-- NOT APPLIED to primary, staging, or production. Do not run until the exact
-- canonical schema is approved and this draft has passed isolated DB tests.
--
-- Design:
--   Finance A approves/rejects.
--   A different Finance B records an externally completed transfer as paid.
--   The database records evidence; it does not send money or call a provider.

begin;

alter table public.seller_payout_requests
  add column if not exists approved_by uuid references public.profiles(id),
  add column if not exists approved_at timestamptz,
  add column if not exists rejected_by uuid references public.profiles(id),
  add column if not exists rejected_at timestamptz,
  add column if not exists rejection_reason text,
  add column if not exists paid_by uuid references public.profiles(id);

-- Fail closed on legacy rows: VALIDATE below intentionally aborts if old rows
-- lack truthful actor/evidence fields. Resolve them in an evidence-backed,
-- separately reviewed migration; never invent historical approver/payer IDs.
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid='public.seller_payout_requests'::regclass and conname='seller_payout_approval_actor_time_pair') then
    alter table public.seller_payout_requests add constraint seller_payout_approval_actor_time_pair
      check ((approved_by is null) = (approved_at is null)) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.seller_payout_requests'::regclass and conname='seller_payout_rejection_actor_time_reason') then
    alter table public.seller_payout_requests add constraint seller_payout_rejection_actor_time_reason
      check (
        (rejected_by is null and rejected_at is null and rejection_reason is null)
        or
        (rejected_by is not null and rejected_at is not null and length(trim(coalesce(rejection_reason,''))) >= 5)
      ) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.seller_payout_requests'::regclass and conname='seller_payout_status_actor_consistency') then
    alter table public.seller_payout_requests add constraint seller_payout_status_actor_consistency
      check (
        (status='requested' and reviewed_by is null and reviewed_at is null and approved_by is null and approved_at is null and rejected_by is null and rejected_at is null and rejection_reason is null and paid_by is null and paid_at is null and transfer_reference is null)
        or
        (status='cancelled' and reviewed_by is null and reviewed_at is null and approved_by is null and approved_at is null and rejected_by is null and rejected_at is null and rejection_reason is null and paid_by is null and paid_at is null and transfer_reference is null)
        or
        (status='approved' and approved_by is not null and approved_at is not null and reviewed_by=approved_by and reviewed_at=approved_at and rejected_by is null and rejected_at is null and rejection_reason is null and paid_by is null and paid_at is null and transfer_reference is null)
        or
        (status='rejected' and approved_by is null and rejected_by is not null and rejected_at is not null and reviewed_by=rejected_by and reviewed_at=rejected_at and length(trim(coalesce(rejection_reason,''))) >= 5 and paid_by is null and paid_at is null and transfer_reference is null)
        or
        (status='paid' and approved_by is not null and approved_at is not null and reviewed_by=approved_by and reviewed_at=approved_at and paid_by is not null and paid_at is not null and approved_by <> paid_by and transfer_reference is not null and length(trim(transfer_reference)) >= 4 and rejected_by is null and rejected_at is null and rejection_reason is null)
      ) not valid;
  end if;
end $$;

-- Validation is deliberately fail-closed for legacy rows. Any invalid legacy
-- approved/paid/rejected request must be dispositioned before this draft can apply.
alter table public.seller_payout_requests validate constraint seller_payout_approval_actor_time_pair;
alter table public.seller_payout_requests validate constraint seller_payout_rejection_actor_time_reason;
alter table public.seller_payout_requests validate constraint seller_payout_status_actor_consistency;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.seller_payout_requests'::regclass
      and conname='seller_payout_approver_payer_must_differ'
  ) then
    alter table public.seller_payout_requests
      add constraint seller_payout_approver_payer_must_differ
      check (approved_by is null or paid_by is null or approved_by <> paid_by);
  end if;
end $$;

create table if not exists public.seller_payout_events (
  id uuid primary key default gen_random_uuid(),
  payout_request_id uuid not null
    references public.seller_payout_requests(id) on delete restrict,
  seller_id uuid not null references public.profiles(id) on delete restrict,
  old_status text,
  new_status text not null,
  actor_id uuid references public.profiles(id),
  approved_by uuid references public.profiles(id),
  paid_by uuid references public.profiles(id),
  transfer_reference text,
  rejection_reason text,
  admin_note text,
  occurred_at timestamptz not null default now()
);

create index if not exists seller_payout_events_request_time_idx
  on public.seller_payout_events(payout_request_id, occurred_at, id);

alter table public.seller_payout_events enable row level security;
drop policy if exists seller_payout_events_owner_admin_read on public.seller_payout_events;
create policy seller_payout_events_owner_admin_read
  on public.seller_payout_events for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.seller_payout_requests r
      where r.id=payout_request_id and r.seller_id=(select auth.uid())
    )
  );
revoke all on public.seller_payout_events from public, anon, authenticated;
grant select on public.seller_payout_events to authenticated;

create or replace function public.reject_seller_payout_event_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Payout audit events are append-only';
end $$;
revoke all on function public.reject_seller_payout_event_mutation() from public, anon, authenticated;

drop trigger if exists seller_payout_events_immutable on public.seller_payout_events;
create trigger seller_payout_events_immutable
before update or delete on public.seller_payout_events
for each row execute function public.reject_seller_payout_event_mutation();

drop trigger if exists seller_payout_events_no_truncate on public.seller_payout_events;
create trigger seller_payout_events_no_truncate
before truncate on public.seller_payout_events
for each statement execute function public.reject_seller_payout_event_mutation();

create or replace function public.capture_seller_payout_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_status text;
  v_status_changed boolean;
begin
  if tg_op = 'INSERT' then
    v_old_status := null;
    v_status_changed := true;
  else
    v_old_status := old.status::text;
    v_status_changed := new.status is distinct from old.status;
  end if;

  if v_status_changed then
    insert into public.seller_payout_events(
      payout_request_id,seller_id,old_status,new_status,actor_id,
      approved_by,paid_by,transfer_reference,rejection_reason,admin_note
    ) values (
      new.id,new.seller_id,v_old_status,new.status::text,auth.uid(),
      new.approved_by,new.paid_by,new.transfer_reference,
      new.rejection_reason,new.admin_note
    );
  end if;
  return new;
end $$;
revoke all on function public.capture_seller_payout_event() from public, anon, authenticated;

drop trigger if exists seller_payout_event_capture on public.seller_payout_requests;
create trigger seller_payout_event_capture
after insert or update on public.seller_payout_requests
for each row execute function public.capture_seller_payout_event();

create or replace function public.admin_review_seller_payout(
  p_request_id uuid,
  p_action text,
  p_admin_note text default null,
  p_transfer_reference text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.seller_payout_requests%rowtype;
  v_account uuid;
  v_clearing uuid;
  v_tx uuid;
  v_balance bigint;
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Admin permission required';
  end if;
  if p_action is null or p_action not in ('approve','reject','mark_paid') then
    raise exception 'Unsupported payout action';
  end if;
  if p_admin_note is not null and length(trim(p_admin_note))>500 then
    raise exception 'Admin note must be 500 characters or fewer';
  end if;

  select * into v_request
  from public.seller_payout_requests
  where id=p_request_id
  for update;
  if not found then raise exception 'Payout request not found'; end if;

  if p_action='approve' then
    if v_request.status<>'requested' then
      raise exception 'Only requested payouts can be approved';
    end if;
    update public.seller_payout_requests
       set status='approved',
           admin_note=nullif(trim(p_admin_note),''),
           reviewed_by=v_actor,
           approved_by=auth.uid(),
           rejected_by=null,
           approved_at=now(),
           rejected_at=null,
           rejection_reason=null,
           reviewed_at=now(),
           updated_at=now()
     where id=p_request_id;
    return;
  elsif p_action='reject' then
    if v_request.status<>'requested' then
      raise exception 'Only requested payouts can be rejected';
    end if;
    if p_admin_note is null or length(trim(p_admin_note))<5 then
      raise exception 'A rejection reason of at least 5 characters is required';
    end if;
    update public.seller_payout_requests
       set status='rejected',
           rejection_reason=trim(p_admin_note),
           rejected_at=now(),
           admin_note=trim(p_admin_note),
           reviewed_by=v_actor,
           rejected_by=v_actor,
           approved_at=null,
           reviewed_at=now(),
           updated_at=now()
     where id=p_request_id;
    return;
  end if;

  if v_request.status<>'approved' then
    raise exception 'Only approved payouts can be marked paid';
  end if;
  if v_request.approved_by is null then
    raise exception 'A recorded approval is required before settlement';
  end if;
  if v_request.approved_by <> auth.uid() then
    null; -- a distinct administrator is required and has been verified
  else
    raise exception 'A different finance administrator must confirm settlement';
  end if;
  if p_transfer_reference is null
     or length(trim(p_transfer_reference))<4
     or length(trim(p_transfer_reference))>200 then
    raise exception 'A verified external transfer reference is required';
  end if;

  select id into v_account
  from public.ledger_accounts
  where seller_id=v_request.seller_id
    and account_type='liability' and is_active and currency='BDT'
  for update;

  select id into v_clearing
  from public.ledger_accounts
  where code='1000' and is_active and currency='BDT';

  if v_account is null or v_clearing is null then
    raise exception 'Seller payable or payment clearing account is missing';
  end if;

  select coalesce(sum(credit_minor-debit_minor),0)::bigint
    into v_balance
  from public.ledger_entries
  where account_id=v_account;
  if v_balance<v_request.amount_minor then
    raise exception 'Seller payable ledger balance is insufficient';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values(
    'seller_payout',v_request.id,
    'Externally verified seller payout '||trim(p_transfer_reference),
    v_actor
  )
  returning id into v_tx;

  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
  values
    (v_tx,v_account,v_request.amount_minor,0),
    (v_tx,v_clearing,0,v_request.amount_minor);

  if not public.ledger_transaction_is_balanced(v_tx) then
    raise exception 'Payout journal is not balanced';
  end if;

  update public.seller_payout_requests
     set status='paid',
         transfer_reference=trim(p_transfer_reference),
         admin_note=nullif(trim(p_admin_note),''),
         paid_by=auth.uid(),
         paid_at=now(),
         updated_at=now()
   where id=p_request_id;
end $$;

revoke all on function public.admin_review_seller_payout(uuid,text,text,text)
  from public,anon;
grant execute on function public.admin_review_seller_payout(uuid,text,text,text)
  to authenticated;

commit;

-- REQUIRED BEFORE ANY APPLICATION:
-- 1. Confirm no legacy paid/approved rows need a reviewed backfill.
-- 2. Apply to a disposable database with migrations 001–009 only.
-- 3. Run release_gate_assertions.sql.
-- 4. With two separate finance-admin JWTs: A approves; A mark_paid must fail;
--    B mark_paid with independently verified external reference succeeds once.
-- 5. Verify rejected payout cannot be paid; rejection reason is mandatory;
--    initial request INSERT and each status transition produce one event;
--    seller cannot mutate events;
--    event UPDATE/DELETE is denied; direct payout table writes are denied.
-- 6. Race two settlement attempts and prove one journal + one paid transition.
-- 7. Review SECURITY DEFINER ownership, RLS, ACLs, trigger behaviour and rollback.
