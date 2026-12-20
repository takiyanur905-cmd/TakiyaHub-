-- TakiyaHub-Staging-specific payout maker-checker remediation.
-- DRAFT ONLY: do not apply to live Staging or any canonical database.
-- Based on read-only Staging inventory on 2026-12-21.
-- This migration intentionally aborts if finalized/under-review legacy payouts
-- exist, because their historical approval actor cannot be truthfully inferred.
-- It does not move money or create a provider integration.

begin;

do $$
begin
  if exists (
    select 1 from public.payouts
    where status in ('under_review','approved','processing','paid','rejected')
  ) then
    raise exception 'Staging payout migration blocked: legacy reviewed/finalized payouts require evidence-backed disposition before actor constraints can be validated';
  end if;
end $$;

alter table public.payouts
  add column if not exists approved_by uuid references auth.users(id),
  add column if not exists approved_at timestamptz,
  add column if not exists paid_by uuid references auth.users(id),
  add column if not exists rejected_by uuid references auth.users(id),
  add column if not exists rejected_at timestamptz,
  add column if not exists rejection_reason text;

alter table public.payouts
  add constraint staging_payout_approval_pair
    check ((approved_by is null) = (approved_at is null)) not valid,
  add constraint staging_payout_rejection_pair
    check (
      (rejected_by is null and rejected_at is null and rejection_reason is null)
      or (rejected_by is not null and rejected_at is not null
          and length(trim(coalesce(rejection_reason,''))) >= 5)
    ) not valid,
  add constraint staging_payout_paid_actor_separation
    check (
      (status <> 'paid' and paid_by is null and paid_at is null)
      or (status = 'paid' and approved_by is not null and approved_at is not null
          and paid_by is not null and paid_by <> approved_by
          and paid_at is not null and proof_uri is not null
          and length(trim(proof_uri)) >= 8)
    ) not valid;

alter table public.payouts validate constraint staging_payout_approval_pair;
alter table public.payouts validate constraint staging_payout_rejection_pair;
alter table public.payouts validate constraint staging_payout_paid_actor_separation;

create table if not exists public.payout_events (
  id uuid primary key default gen_random_uuid(),
  payout_id uuid not null references public.payouts(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  old_status text,
  new_status text not null,
  actor_id uuid references auth.users(id),
  approved_by uuid references auth.users(id),
  paid_by uuid references auth.users(id),
  rejected_by uuid references auth.users(id),
  proof_uri text,
  rejection_reason text,
  occurred_at timestamptz not null default now()
);

create index if not exists payout_events_payout_time_idx
  on public.payout_events(payout_id, occurred_at, id);

alter table public.payout_events enable row level security;
revoke all on public.payout_events from public, anon, authenticated;
grant select on public.payout_events to authenticated;
drop policy if exists payout_events_finance_or_seller_read on public.payout_events;
create policy payout_events_finance_or_seller_read
  on public.payout_events for select to authenticated
  using (
    public.is_finance_admin()
    or seller_id = (select auth.uid())
  );

create or replace function public.reject_payout_event_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Payout events are append-only';
end;
$$;
revoke all on function public.reject_payout_event_mutation() from public, anon, authenticated;
drop trigger if exists payout_events_immutable on public.payout_events;
create trigger payout_events_immutable
before update or delete on public.payout_events
for each row execute function public.reject_payout_event_mutation();
drop trigger if exists payout_events_no_truncate on public.payout_events;
create trigger payout_events_no_truncate
before truncate on public.payout_events
for each statement execute function public.reject_payout_event_mutation();

create or replace function public.capture_payout_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.payout_events(
      payout_id,seller_id,old_status,new_status,actor_id,
      approved_by,paid_by,rejected_by,proof_uri,rejection_reason
    ) values (
      new.id,new.seller_id,null,new.status,auth.uid(),
      new.approved_by,new.paid_by,new.rejected_by,
      new.proof_uri,new.rejection_reason
    );
  elsif new.status is distinct from old.status then
    insert into public.payout_events(
      payout_id,seller_id,old_status,new_status,actor_id,
      approved_by,paid_by,rejected_by,proof_uri,rejection_reason
    ) values (
      new.id,new.seller_id,old.status,new.status,auth.uid(),
      new.approved_by,new.paid_by,new.rejected_by,
      new.proof_uri,new.rejection_reason
    );
  end if;
  return new;
end;
$$;
revoke all on function public.capture_payout_event() from public, anon, authenticated;
drop trigger if exists payout_event_capture on public.payouts;
create trigger payout_event_capture
after insert or update on public.payouts
for each row execute function public.capture_payout_event();

create or replace function public.admin_review_payout(
  p_payout_id uuid,
  p_decision text,
  p_reason text,
  p_proof_uri text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.payouts%rowtype;
  v_actor uuid := auth.uid();
  v_seller_payable uuid;
  v_cash_clearing uuid;
  v_available_paisa bigint;
begin
  if v_actor is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_decision is null or p_decision not in ('approved','rejected','paid')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid payout decision or reason';
  end if;

  select * into v from public.payouts
   where id=p_payout_id for update;
  if not found then raise exception 'payout not found'; end if;
  if v.seller_id=v_actor then raise exception 'seller cannot review own payout'; end if;

  if p_decision='approved' then
    if v.status not in ('requested','under_review') then
      raise exception 'only requested payouts can be approved';
    end if;
    update public.payouts
       set status='approved', reviewed_by=v_actor, reviewed_at=now(),
           approved_by=v_actor, approved_at=now()
     where id=p_payout_id;

  elsif p_decision='rejected' then
    if v.status not in ('requested','under_review') then
      raise exception 'only requested payouts can be rejected';
    end if;
    update public.payouts
       set status='rejected', reviewed_by=v_actor, reviewed_at=now(),
           rejected_by=v_actor, rejected_at=now(),
           rejection_reason=trim(p_reason)
     where id=p_payout_id;

  else
    if v.status not in ('approved','processing') then
      raise exception 'only approved payouts can be marked paid';
    end if;
    if v.approved_by is null or v.approved_at is null then
      raise exception 'recorded approval is required';
    end if;
    if v.approved_by=v_actor then
      raise exception 'a different finance administrator must confirm payment';
    end if;
    if p_proof_uri is null or length(trim(p_proof_uri)) < 8 then
      raise exception 'external transfer proof is required';
    end if;
    -- Require mapped seller liability and provider-clearing accounts; do not
    -- record a paid transition without its balanced accounting journal.
    select id into v_seller_payable
      from public.ledger_accounts
     where owner_user_id=v.seller_id and account_type='liability'
       and account_code='seller-payable:'||v.seller_id::text
       and is_active and currency='BDT'
     for update;
    select id into v_cash_clearing
      from public.ledger_accounts
     where account_code='cash_clearing' and account_type='asset'
       and is_active and currency='BDT';
    if v_seller_payable is null or v_cash_clearing is null then
      raise exception 'seller payable or cash clearing ledger account is missing';
    end if;

    -- The seller liability row is locked above, serializing settlements for
    -- this seller. Never allow the liability to become negative: only the
    -- currently earned, not-yet-paid credit balance may be settled.
    select coalesce(sum(credit_paisa - debit_paisa),0)::bigint
      into v_available_paisa
      from public.journal_lines
     where account_id=v_seller_payable;
    if v_available_paisa < v.amount_paisa then
      raise exception 'seller payable balance is insufficient';
    end if;

    perform public.post_journal_entry(
      'seller-payout:' || p_payout_id::text,
      'seller_payout',p_payout_id,
      'Externally verified seller payout ' || trim(p_proof_uri),
      jsonb_build_array(
        jsonb_build_object('account_id',v_seller_payable,'debit_paisa',v.amount_paisa,'credit_paisa',0),
        jsonb_build_object('account_id',v_cash_clearing,'debit_paisa',0,'credit_paisa',v.amount_paisa)
      )
    );

    update public.payouts
       set status='paid', paid_by=v_actor, paid_at=now(),
           proof_uri=trim(p_proof_uri)
     where id=p_payout_id;
  end if;

  insert into public.payout_reviews(
    payout_id,decision,reviewer_id,reason,proof_uri
  ) values (
    p_payout_id,p_decision,v_actor,trim(p_reason),
    case when p_decision='paid' then trim(p_proof_uri) else null end
  );
end;
$$;

revoke all on function public.admin_review_payout(uuid,text,text,text)
  from public, anon;
grant execute on function public.admin_review_payout(uuid,text,text,text)
  to authenticated;


-- Refund completion uses the same two-person control: the finance admin who
-- approved a refund cannot also confirm its provider execution.
do $$
begin
  if exists (select 1 from public.refunds where status='completed') then
    raise exception 'Staging refund migration blocked: completed legacy refunds have no verified completion actor';
  end if;
end $$;

alter table public.refunds
  add column if not exists completed_by uuid references auth.users(id),
  add column if not exists completed_at timestamptz;

alter table public.refunds
  add constraint staging_refund_completion_actor_pair
  check (
    (status <> 'completed' and completed_by is null and completed_at is null)
    or
    (status = 'completed' and approved_by is not null and completed_by is not null
     and completed_by <> approved_by and completed_at is not null)
  ) not valid;
alter table public.refunds validate constraint staging_refund_completion_actor_pair;

create or replace function public.admin_complete_refund(
  p_refund_id uuid,
  p_provider_reference text,
  p_proof_uri text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
 v_ref public.refunds%rowtype;
 v_payment public.payments%rowtype;
 v_order public.orders%rowtype;
 v_comm public.commissions%rowtype;
 v_reverse bigint;
 v_target_reverse bigint;
 v_prior_reverse bigint;
 v_entry uuid;
 v_refundable bigint;
 v_cash uuid;
 v_refund_liability uuid;
 v_comm_expense uuid;
begin
 if auth.uid() is null or not public.is_finance_admin() then
   raise exception 'finance administrator required';
 end if;
 if length(trim(coalesce(p_provider_reference,'')))<4
    or length(trim(coalesce(p_proof_uri,'')))<8
    or length(trim(coalesce(p_reason,'')))<5 then
   raise exception 'provider reference, proof and reason required';
 end if;
 select * into v_ref from public.refunds where id=p_refund_id for update;
 if not found or v_ref.status not in ('approved','processing') then
   raise exception 'refund is not ready for provider confirmation';
 end if;
 if v_ref.approved_by is null or v_ref.approved_by=auth.uid() then
   raise exception 'a different finance administrator must confirm refund execution';
 end if;
 select * into v_payment from public.payments where id=v_ref.payment_id for update;
 select * into v_order from public.orders where id=v_payment.order_id for update;
 select id into v_cash from public.ledger_accounts
  where account_code='cash_clearing' and is_active;
 select id into v_refund_liability from public.ledger_accounts
  where account_code='refunds_payable' and is_active;
 select id into v_comm_expense from public.ledger_accounts
  where account_code='seller_commission_reversal' and is_active;
 if v_cash is null or v_refund_liability is null or v_comm_expense is null then
   raise exception 'ledger accounts are not configured';
 end if;

 insert into public.journal_entries(idempotency_key,source_type,source_id,description,posted_by)
 values('refund:'||p_refund_id::text,'refund',p_refund_id,
        'Provider-confirmed customer refund',auth.uid())
 on conflict(idempotency_key) do nothing returning id into v_entry;
 if v_entry is not null then
   insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
   values(v_entry,v_refund_liability,v_ref.amount_paisa,0),
         (v_entry,v_cash,0,v_ref.amount_paisa);
 end if;

 if v_order.seller_id is not null then
   select * into v_comm from public.commissions
    where order_id=v_order.id and seller_id=v_order.seller_id for update;
   if found and v_comm.amount_paisa>0 then
     select coalesce(sum(amount_paisa),0) into v_refundable
       from public.refunds
      where payment_id=v_ref.payment_id and status='completed';
     -- Compute the cumulative target, then post only the incremental delta.
     -- Without subtracting prior adjustments, a 20% refund followed by 30%
     -- incorrectly records 20% + 50% = 70% commission reversal.
     v_target_reverse := least(v_comm.amount_paisa,
       floor(v_comm.amount_paisa::numeric*(v_refundable+v_ref.amount_paisa)
       / greatest(v_payment.amount_paisa,1))::bigint);
     select coalesce(sum(amount_paisa),0)::bigint into v_prior_reverse
       from public.commission_adjustments
      where commission_id=v_comm.id;
     v_reverse := greatest(v_target_reverse-v_prior_reverse,0);

     if v_reverse>0 then
       insert into public.commission_adjustments(commission_id,refund_id,amount_paisa,reason)
       values(v_comm.id,v_ref.id,v_reverse,trim(p_reason))
       on conflict(commission_id,refund_id) do nothing;
       if not exists(select 1 from public.journal_entries
          where idempotency_key='refund-commission:'||v_ref.id::text) then
         insert into public.journal_entries(idempotency_key,source_type,source_id,description,posted_by)
         values('refund-commission:'||v_ref.id::text,'commission_refund',v_ref.id,
                'Incremental commission reversal for refund',auth.uid())
         returning id into v_entry;
         insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
         values(v_entry,v_comm_expense,v_reverse,0),
               (v_entry,v_refund_liability,0,v_reverse);
       end if;
     end if;
     if v_target_reverse>=v_comm.amount_paisa then
       update public.commissions set status='reversed' where id=v_comm.id;
     end if;
   end if;
 end if;

 update public.refunds
    set status='completed',completed_by=auth.uid(),completed_at=now()
  where id=v_ref.id;
 insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
 values(v_ref.id,'completed',auth.uid(),trim(p_reason))
 on conflict(refund_id,decision) do nothing;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
 values(auth.uid(),'refund.provider_confirmed','refund',v_ref.id,
   jsonb_build_object('provider_reference',p_provider_reference,
                      'proof_uri',p_proof_uri,'reason',trim(p_reason)));
end;
$$;
revoke all on function public.admin_complete_refund(uuid,text,text,text) from public,anon;
grant execute on function public.admin_complete_refund(uuid,text,text,text) to authenticated;

commit;

-- This migration records an externally completed payout only. It does not
-- initiate a transfer. The journal call requires an existing seller-specific
-- liability account and the cash_clearing asset account; this draft creates
-- neither. A provider integration and two-admin end-to-end verification remain
-- separate release gates. Do not enable settlement until all gates pass.
