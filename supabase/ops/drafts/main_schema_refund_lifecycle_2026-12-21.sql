-- MAIN-SCHEMA REFUND LIFECYCLE — REVIEW DRAFT ONLY.
-- Target: canonical Marketplace schema after migrations 001–013.
-- Do not apply to Live. This file is intentionally under ops/drafts, not migrations.
-- Preconditions: migration 013 Seller NET accounting is applied in the target test schema;
-- current owner-approved 0%% policy requires total Seller NET == captured BDT gross.
-- No provider API is called: completion records an externally executed refund only.

begin;

create table if not exists public.refund_requests (
  id uuid primary key default gen_random_uuid(),
  payment_record_id uuid not null references public.payment_records(id) on delete restrict,
  order_id uuid not null references public.orders(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  amount_minor bigint not null check (amount_minor > 0),
  status text not null default 'requested'
    check (status in ('requested','approved','rejected','completed')),
  review_class text not null default 'standard'
    check (review_class in ('standard','exception_review')),
  eligibility_checked_at timestamptz not null default now(),
  customer_reason text not null check (length(trim(customer_reason)) between 5 and 500),
  review_reason text,
  completion_reason text,
  approved_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  completed_by uuid references public.profiles(id),
  completed_at timestamptz,
  provider_reference text,
  proof_reference text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (review_reason is null or length(trim(review_reason)) between 5 and 500),
  check (completion_reason is null or length(trim(completion_reason)) between 5 and 500),
  check (provider_reference is null or length(trim(provider_reference)) between 4 and 200),
  check (proof_reference is null or length(trim(proof_reference)) between 8 and 500)
);

alter table public.refund_requests
  add column if not exists review_class text not null default 'standard';
alter table public.refund_requests
  add column if not exists eligibility_checked_at timestamptz not null default now();
do $$ begin
  if not exists(select 1 from pg_constraint where conname='refund_requests_review_class_check'
    and conrelid='public.refund_requests'::regclass) then
    alter table public.refund_requests add constraint refund_requests_review_class_check
      check (review_class in ('standard','exception_review'));
  end if;
end $$;

create unique index if not exists refund_requests_provider_reference_uq
  on public.refund_requests(provider_reference)
  where provider_reference is not null;
create index if not exists refund_requests_customer_created_idx
  on public.refund_requests(customer_id, created_at desc);
create index if not exists refund_requests_payment_status_idx
  on public.refund_requests(payment_record_id, status);

create table if not exists public.refund_events (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null references public.refund_requests(id) on delete restrict,
  actor_id uuid references public.profiles(id),
  event_type text not null check (event_type in ('requested','approved','rejected','completed')),
  details jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);
create index if not exists refund_events_request_time_idx
  on public.refund_events(refund_request_id, occurred_at);

create table if not exists public.refund_seller_adjustments (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null references public.refund_requests(id) on delete restrict,
  seller_id uuid not null references public.profiles(id) on delete restrict,
  amount_minor bigint not null check (amount_minor > 0),
  created_at timestamptz not null default now(),
  unique(refund_request_id, seller_id)
);
create index if not exists refund_seller_adjustments_seller_idx
  on public.refund_seller_adjustments(seller_id, refund_request_id);

alter table public.refund_requests enable row level security;
alter table public.refund_events enable row level security;
alter table public.refund_seller_adjustments enable row level security;

drop policy if exists refund_requests_owner_admin_read on public.refund_requests;
create policy refund_requests_owner_admin_read on public.refund_requests
  for select to authenticated
  using (customer_id=(select auth.uid()) or public.is_admin());

drop policy if exists refund_events_owner_admin_read on public.refund_events;
create policy refund_events_owner_admin_read on public.refund_events
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.refund_requests r
       where r.id=refund_events.refund_request_id
         and r.customer_id=(select auth.uid())
    )
  );

drop policy if exists refund_seller_adjustments_admin_read on public.refund_seller_adjustments;
create policy refund_seller_adjustments_admin_read on public.refund_seller_adjustments
  for select to authenticated using (public.is_admin());

revoke all on public.refund_requests, public.refund_events,
  public.refund_seller_adjustments from anon, authenticated;
grant select on public.refund_requests, public.refund_events,
  public.refund_seller_adjustments to authenticated;

create or replace function public.request_order_refund(
  p_payment_record_id uuid,
  p_amount_minor bigint,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
  v_reserved bigint;
  v_item_count integer;
  v_unknown_count integer;
  v_exception_count integer;
  v_review_class text;
  v_refund_id uuid;
begin
  if v_actor is null then raise exception 'Authentication required'; end if;
  if p_amount_minor is null or p_amount_minor<=0
     or length(trim(coalesce(p_reason,'')))<5
     or length(trim(coalesce(p_reason,'')))>500 then
    raise exception 'A positive refund amount and reason of 5–500 characters are required';
  end if;

  select * into v_payment from public.payment_records
   where id=p_payment_record_id for update;
  if not found or v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Only a verified, not-fully-refunded payment can be refunded';
  end if;

  select * into v_order from public.orders
   where id=v_payment.order_id for update;
  if not found or v_order.customer_id<>v_actor then
    raise exception 'Refund payment does not belong to the signed-in customer';
  end if;

  if not exists (
    select 1 from public.profiles p
     where p.id=v_actor and p.role='customer' and p.is_active=true
  ) then
    raise exception 'Active customer account required';
  end if;

  if v_order.status not in ('paid','processing','completed') then
    raise exception 'Only paid, processing or completed orders can be considered for refund';
  end if;

  -- Lock order items after payment and order rows. This serializes refund requests
  -- against service events and trusted digital-access grants.
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  select count(*)::integer,
         count(*) filter (where oi.delivery_type_snapshot='unknown')::integer,
         count(*) filter (where
           exists(select 1 from public.digital_access_grants dag
                   where dag.order_item_id=oi.id)
           or exists(select 1 from public.service_delivery_events sde
                      where sde.order_item_id=oi.id
                        and sde.event_type in ('started','completed'))
           or (oi.delivery_type_snapshot='service' and v_order.status='completed'))::integer
    into v_item_count,v_unknown_count,v_exception_count
    from public.order_items oi where oi.order_id=v_order.id;

  if v_item_count=0 or v_unknown_count>0 then
    raise exception 'Refund eligibility is unavailable for empty or legacy unknown-delivery orders';
  end if;

  if v_exception_count>0 and v_exception_count<v_item_count then
    raise exception 'Mixed eligible and delivered items require item-level refund allocation; request blocked';
  end if;

  if v_exception_count=v_item_count then
    v_review_class:='exception_review';
  else
    v_review_class:='standard';
    if v_order.created_at>now()
       or now()>v_order.created_at+interval '168 hours' then
      raise exception 'Standard refund requests must be submitted within 7 days of order creation';
    end if;
  end if;

  select coalesce(sum(amount_minor),0)::bigint into v_reserved
    from public.refund_requests
   where payment_record_id=v_payment.id
     and status in ('requested','approved','completed');

  if v_reserved+p_amount_minor>v_payment.amount_minor then
    raise exception 'Requested, approved and completed refunds cannot exceed captured payment';
  end if;

  insert into public.refund_requests(
    payment_record_id,order_id,customer_id,amount_minor,customer_reason,
    review_class,eligibility_checked_at
  ) values (
    v_payment.id,v_order.id,v_actor,p_amount_minor,trim(p_reason),
    v_review_class,now()
  ) returning id into v_refund_id;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund_id,v_actor,'requested',
    jsonb_build_object('amount_minor',p_amount_minor,'reason',trim(p_reason),'review_class',v_review_class));

  return v_refund_id;
end;
$function$;

create or replace function public.admin_review_order_refund(
  p_refund_request_id uuid,
  p_decision text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_refund public.refund_requests%rowtype;
  v_actor uuid := auth.uid();
  v_payment_id uuid;
  v_order_id uuid;
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if p_decision is null or p_decision not in ('approved','rejected')
     or length(trim(coalesce(p_reason,'')))<5
     or length(trim(coalesce(p_reason,'')))>500 then
    raise exception 'Valid refund decision and review reason are required';
  end if;

  select payment_record_id,order_id into v_payment_id,v_order_id
    from public.refund_requests where id=p_refund_request_id;
  if v_payment_id is null or v_order_id is null then
    raise exception 'Refund request not found';
  end if;
  select * into v_payment from public.payment_records
   where id=v_payment_id for update;
  if not found or v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Refund payment is no longer eligible for review';
  end if;
  select * into v_order from public.orders where id=v_order_id for update;
  if not found then raise exception 'Refund order is missing'; end if;
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  select * into v_refund from public.refund_requests
   where id=p_refund_request_id for update;
  if not found or v_refund.status<>'requested' then
    raise exception 'Refund request is not awaiting review';
  end if;
  if v_refund.payment_record_id<>v_payment.id
     or v_refund.order_id<>v_order.id
     or v_refund.customer_id<>v_order.customer_id then
    raise exception 'Refund payment/order/customer linkage is inconsistent';
  end if;
  if v_refund.review_class='standard' then
    if v_refund.eligibility_checked_at>v_order.created_at+interval '168 hours'
       or exists(select 1 from public.digital_access_grants dag
          join public.order_items oi on oi.id=dag.order_item_id
         where oi.order_id=v_order.id)
       or exists(select 1 from public.service_delivery_events sde
          join public.order_items oi on oi.id=sde.order_item_id
         where oi.order_id=v_order.id
           and sde.event_type in ('started','completed'))
       or (v_order.status='completed' and exists(
          select 1 from public.order_items oi
           where oi.order_id=v_order.id and oi.delivery_type_snapshot='service')) then
      raise exception 'Standard refund eligibility changed; Admin review blocked';
    end if;
  end if;

  update public.refund_requests
     set status=p_decision,
         review_reason=trim(p_reason),
         approved_by=case when p_decision='approved' then v_actor else null end,
         reviewed_at=now(),
         updated_at=now()
   where id=v_refund.id;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund.id,v_actor,p_decision,
    jsonb_build_object('reason',trim(p_reason),'review_class',v_refund.review_class));
end;
$function$;
create or replace function public.admin_complete_order_refund(
  p_refund_request_id uuid,
  p_provider_reference text,
  p_proof_reference text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_payment_id uuid;
  v_order_id uuid;
  v_refund public.refund_requests%rowtype;
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
  v_payment_tx uuid;
  v_refund_tx uuid;
  v_cash uuid;
  v_cumulative_before bigint;
  v_cumulative_after bigint;
  v_original_seller_total bigint;
  v_prior_adjustment_total bigint;
  v_delta_total bigint := 0;
  v_seller record;
  v_prior_seller_adjusted bigint;
  v_seller_delta bigint;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if length(trim(coalesce(p_provider_reference,'')))<4
     or length(trim(coalesce(p_provider_reference,'')))>200
     or length(trim(coalesce(p_proof_reference,'')))<8
     or length(trim(coalesce(p_proof_reference,'')))>500
     or length(trim(coalesce(p_reason,'')))<5
     or length(trim(coalesce(p_reason,'')))>500 then
    raise exception 'Provider refund reference, proof reference and reason are required';
  end if;

  -- Lock order: payment row, order row, order items by UUID, then refund row.
  select payment_record_id,order_id into v_payment_id,v_order_id
    from public.refund_requests where id=p_refund_request_id;
  if v_payment_id is null or v_order_id is null then
    raise exception 'Refund request not found';
  end if;

  select * into v_payment from public.payment_records
   where id=v_payment_id for update;
  if not found then raise exception 'Original payment record is missing'; end if;
  if v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Payment is not refundable or has already been fully refunded';
  end if;

  select * into v_order from public.orders
   where id=v_order_id for update;
  if not found then raise exception 'Refund order is missing'; end if;
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  select * into v_refund from public.refund_requests
   where id=p_refund_request_id for update;
  if not found or v_refund.status<>'approved' then
    raise exception 'Only an approved refund can be completed';
  end if;
  if v_refund.approved_by is null then
    raise exception 'Refund approval attribution is missing';
  end if;
  if v_refund.approved_by=v_actor then
    raise exception 'A different administrator must confirm refund completion';
  end if;

  if v_order.id<>v_refund.order_id or v_order.customer_id<>v_refund.customer_id then
    raise exception 'Refund order/customer ownership is inconsistent';
  end if;
  if v_refund.review_class='standard' then
    if v_refund.eligibility_checked_at>v_order.created_at+interval '168 hours'
       or exists(select 1 from public.digital_access_grants dag
          join public.order_items oi on oi.id=dag.order_item_id
         where oi.order_id=v_order.id)
       or exists(select 1 from public.service_delivery_events sde
          join public.order_items oi on oi.id=sde.order_item_id
         where oi.order_id=v_order.id
           and sde.event_type in ('started','completed'))
       or (v_order.status='completed' and exists(
          select 1 from public.order_items oi
           where oi.order_id=v_order.id and oi.delivery_type_snapshot='service')) then
      raise exception 'Standard refund eligibility changed; completion blocked for special review';
    end if;
  end if;
  if v_payment.order_id<>v_order.id or v_payment.amount_minor<=0
     or v_payment.currency<>'BDT' then
    raise exception 'Original payment does not match the refund order contract';
  end if;
  if v_order.currency<>'BDT' or v_order.total_minor<>v_payment.amount_minor
     or v_order.subtotal_minor<>v_payment.amount_minor
     or v_order.commission_minor<>v_payment.amount_minor then
    raise exception 'Refund is blocked: original order does not satisfy approved 0%% Seller NET accounting';
  end if;

  select coalesce(sum(amount_minor),0)::bigint into v_cumulative_before
    from public.refund_requests
   where payment_record_id=v_payment.id
     and status='completed'
     and id<>v_refund.id;
  v_cumulative_after:=v_cumulative_before+v_refund.amount_minor;
  if v_refund.amount_minor<=0 or v_cumulative_after>v_payment.amount_minor then
    raise exception 'Cumulative completed refunds cannot exceed captured gross';
  end if;

  select id into v_payment_tx from public.ledger_transactions
   where reference_type='order_payment' and reference_id=v_order.id;
  if v_payment_tx is null then raise exception 'Original payment journal is missing'; end if;

  select id into v_cash from public.ledger_accounts
   where code='1000' and account_type='asset' and currency='BDT' and is_active;
  if v_cash is null or
     (select count(*) from public.ledger_accounts
       where code='1000' and account_type='asset' and currency='BDT' and is_active)<>1 then
    raise exception 'Exactly one active BDT cash-clearing asset account is required';
  end if;

  if (select coalesce(sum(debit_minor),0)
        from public.ledger_entries
       where transaction_id=v_payment_tx and account_id=v_cash)<>v_payment.amount_minor
     or not public.ledger_transaction_is_balanced(v_payment_tx) then
    raise exception 'Original payment journal does not reconcile to captured gross';
  end if;

  select coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint
    into v_original_seller_total
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where e.transaction_id=v_payment_tx
     and a.seller_id is not null
     and a.account_type='liability'
     and a.currency='BDT';
  if v_original_seller_total<>v_payment.amount_minor then
    raise exception 'Original Seller Payable credits do not equal captured gross under 0%% policy';
  end if;

  if exists (
    select 1 from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
    where e.transaction_id=v_payment_tx
      and a.code in ('2200','4000')
      and e.credit_minor>0
  ) then
    raise exception 'Original payment journal contains a retained residual or Marketplace income contrary to 0%% policy';
  end if;

  select coalesce(sum(a.amount_minor),0)::bigint into v_prior_adjustment_total
    from public.refund_seller_adjustments a
    join public.refund_requests r on r.id=a.refund_request_id
   where r.payment_record_id=v_payment.id;
  if v_prior_adjustment_total<>v_cumulative_before then
    raise exception 'Prior Seller NET refund adjustments do not reconcile to completed refund total';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values('order_refund',v_refund.id,
    'Externally confirmed customer refund; proportional Seller NET reversal',v_actor)
  returning id into v_refund_tx;

  -- Recompute the cumulative target across all sellers, using Largest Remainder
  -- so the per-seller targets sum exactly to cumulative refunded paisa.
  for v_seller in
    with original_seller_net as (
      select a.seller_id,a.id as account_id,
             sum(e.credit_minor-e.debit_minor)::bigint as original_net
        from public.ledger_entries e
        join public.ledger_accounts a on a.id=e.account_id
       where e.transaction_id=v_payment_tx
         and a.seller_id is not null
         and a.account_type='liability'
         and a.currency='BDT'
       group by a.seller_id,a.id
    ),
    base_targets as (
      select seller_id,account_id,original_net,
             floor(v_cumulative_after::numeric*original_net/v_payment.amount_minor)::bigint as base_target,
             mod(v_cumulative_after::numeric*original_net,v_payment.amount_minor::numeric) as remainder_value
        from original_seller_net
    ),
    ranked_targets as (
      select seller_id,account_id,original_net,base_target,
             (v_cumulative_after-sum(base_target) over ()) as remaining_units,
             row_number() over (order by remainder_value desc,seller_id) as remainder_rank
        from base_targets
    )
    select seller_id,account_id,
           base_target + case when remainder_rank<=remaining_units then 1 else 0 end as cumulative_target
      from ranked_targets
     order by seller_id
  loop
    select coalesce(sum(a.amount_minor),0)::bigint into v_prior_seller_adjusted
      from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
     where r.payment_record_id=v_payment.id and a.seller_id=v_seller.seller_id;

    v_seller_delta:=v_seller.cumulative_target-v_prior_seller_adjusted;
    if v_seller_delta<0 then
      raise exception 'Cumulative Seller NET refund target moved backwards';
    end if;

    if v_seller_delta>0 then
      insert into public.refund_seller_adjustments(
        refund_request_id,seller_id,amount_minor
      ) values(v_refund.id,v_seller.seller_id,v_seller_delta);

      insert into public.ledger_entries(
        transaction_id,account_id,debit_minor,credit_minor
      ) values(v_refund_tx,v_seller.account_id,v_seller_delta,0);

      v_delta_total:=v_delta_total+v_seller_delta;
    end if;
  end loop;

  if v_delta_total<>v_refund.amount_minor then
    raise exception 'Seller NET reversal delta does not equal refund gross';
  end if;

  insert into public.ledger_entries(
    transaction_id,account_id,debit_minor,credit_minor
  ) values(v_refund_tx,v_cash,0,v_refund.amount_minor);

  if not public.ledger_transaction_is_balanced(v_refund_tx) then
    raise exception 'Refund reversal journal is not balanced';
  end if;

  update public.refund_requests
     set status='completed',
         completion_reason=trim(p_reason),
         provider_reference=trim(p_provider_reference),
         proof_reference=trim(p_proof_reference),
         completed_by=v_actor,
         completed_at=now(),
         updated_at=now()
   where id=v_refund.id;

  update public.payment_records
     set status=case when v_cumulative_after=v_payment.amount_minor
                     then 'refunded' else 'partially_refunded' end
   where id=v_payment.id;

  if v_cumulative_after=v_payment.amount_minor then
    update public.orders set status='refunded',updated_at=now()
     where id=v_order.id;
  end if;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund.id,v_actor,'completed',
    jsonb_build_object(
      'provider_reference',trim(p_provider_reference),
      'proof_reference',trim(p_proof_reference),
      'reason',trim(p_reason),
      'seller_net_reversal_minor',v_delta_total,
      'cumulative_refunds_minor',v_cumulative_after
    ));
end;
$function$;

revoke all on function public.request_order_refund(uuid,bigint,text)
  from public,anon,authenticated;
grant execute on function public.request_order_refund(uuid,bigint,text)
  to authenticated;
revoke all on function public.admin_review_order_refund(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.admin_review_order_refund(uuid,text,text)
  to authenticated;
revoke all on function public.admin_complete_order_refund(uuid,text,text,text)
  from public,anon,authenticated;
grant execute on function public.admin_complete_order_refund(uuid,text,text,text)
  to authenticated;

commit;
