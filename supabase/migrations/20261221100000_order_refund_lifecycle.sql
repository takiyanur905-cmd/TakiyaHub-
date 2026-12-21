-- Canonical Main-schema refund lifecycle (BDT minor units).
-- Forward-only migration. Apply only after isolated CI and a separately approved release.
-- Provider money movement is external: this RPC records only independently verified settlement.
begin;

create table if not exists public.refund_requests (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  order_item_id uuid not null references public.order_items(id) on delete restrict,
  payment_id uuid not null references public.payment_records(id) on delete restrict,
  buyer_id uuid not null references public.profiles(id) on delete restrict,
  requested_amount_minor bigint not null check (requested_amount_minor > 0),
  reason text not null check (length(trim(reason)) between 5 and 1000),
  status text not null default 'requested'
    check (status in ('requested','approved','rejected','settled','cancelled')),
  requested_at timestamptz not null default now(),
  approved_by uuid references public.profiles(id),
  approved_at timestamptz,
  rejected_by uuid references public.profiles(id),
  rejected_at timestamptz,
  rejection_reason text,
  settled_by uuid references public.profiles(id),
  settled_at timestamptz,
  provider text,
  provider_refund_reference text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (status='requested' and approved_by is null and approved_at is null and rejected_by is null and rejected_at is null and settled_by is null and settled_at is null and provider_refund_reference is null)
    or (status='approved' and approved_by is not null and approved_at is not null and rejected_by is null and rejected_at is null and settled_by is null and settled_at is null and provider_refund_reference is null)
    or (status='rejected' and rejected_by is not null and rejected_at is not null and length(trim(coalesce(rejection_reason,'')))>=5 and settled_by is null and settled_at is null and provider_refund_reference is null)
    or (status='cancelled' and approved_by is null and approved_at is null and rejected_by is null and rejected_at is null and settled_by is null and settled_at is null and provider_refund_reference is null)
    or (status='settled' and approved_by is not null and approved_at is not null and settled_by is not null and settled_at is not null and approved_by<>settled_by and provider_refund_reference is not null and length(trim(provider_refund_reference))>=4 and provider is not null)
  )
);
create index if not exists refund_requests_order_status_idx
  on public.refund_requests(order_id,status,created_at);
create index if not exists refund_requests_item_status_idx
  on public.refund_requests(order_item_id,status,created_at);
create index if not exists refund_requests_buyer_idx
  on public.refund_requests(buyer_id,created_at desc);

create table if not exists public.refund_allocations (
  id uuid primary key default gen_random_uuid(),
  refund_id uuid not null references public.refund_requests(id) on delete restrict,
  account_id uuid not null references public.ledger_accounts(id) on delete restrict,
  amount_minor bigint not null check (amount_minor > 0),
  created_at timestamptz not null default now(),
  unique(refund_id,account_id)
);

create table if not exists public.refund_events (
  id uuid primary key default gen_random_uuid(),
  refund_id uuid not null references public.refund_requests(id) on delete restrict,
  order_id uuid not null references public.orders(id) on delete restrict,
  old_status text,
  new_status text not null,
  actor_id uuid references public.profiles(id),
  approved_by uuid references public.profiles(id),
  settled_by uuid references public.profiles(id),
  provider_refund_reference text,
  reason text,
  occurred_at timestamptz not null default now()
);
create index if not exists refund_events_refund_time_idx
  on public.refund_events(refund_id,occurred_at,id);

alter table public.refund_requests enable row level security;
alter table public.refund_allocations enable row level security;
alter table public.refund_events enable row level security;
drop policy if exists refund_requests_buyer_admin_read on public.refund_requests;
create policy refund_requests_buyer_admin_read on public.refund_requests
  for select to authenticated using (buyer_id=(select auth.uid()) or public.is_admin());
drop policy if exists refund_events_buyer_admin_read on public.refund_events;
create policy refund_events_buyer_admin_read on public.refund_events
  for select to authenticated using (
    public.is_admin() or exists (
      select 1 from public.refund_requests r
      where r.id=refund_id and r.buyer_id=(select auth.uid())
    )
  );
revoke all on public.refund_requests,public.refund_allocations,public.refund_events from public,anon,authenticated;
grant select on public.refund_requests,public.refund_events to authenticated;

create or replace function public.reject_refund_history_mutation()
returns trigger language plpgsql set search_path = ''
as $$
begin
  raise exception 'Refund financial history is append-only';
end $$;
revoke all on function public.reject_refund_history_mutation() from public,anon,authenticated;
drop trigger if exists refund_allocations_immutable on public.refund_allocations;
create trigger refund_allocations_immutable before update or delete
  on public.refund_allocations for each row execute function public.reject_refund_history_mutation();
drop trigger if exists refund_allocations_no_truncate on public.refund_allocations;
create trigger refund_allocations_no_truncate before truncate
  on public.refund_allocations for each statement execute function public.reject_refund_history_mutation();
drop trigger if exists refund_events_immutable on public.refund_events;
create trigger refund_events_immutable before update or delete
  on public.refund_events for each row execute function public.reject_refund_history_mutation();
drop trigger if exists refund_events_no_truncate on public.refund_events;
create trigger refund_events_no_truncate before truncate
  on public.refund_events for each statement execute function public.reject_refund_history_mutation();

create or replace function public.capture_refund_event()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_old text;
begin
  if tg_op='INSERT' then v_old:=null; else v_old:=old.status; end if;
  if tg_op='INSERT' or new.status is distinct from old.status then
    insert into public.refund_events(
      refund_id,order_id,old_status,new_status,actor_id,approved_by,settled_by,
      provider_refund_reference,reason
    ) values (
      new.id,new.order_id,v_old,new.status,auth.uid(),new.approved_by,new.settled_by,
      new.provider_refund_reference,coalesce(new.rejection_reason,new.reason)
    );
  end if;
  return new;
end $$;
revoke all on function public.capture_refund_event() from public,anon,authenticated;
drop trigger if exists refund_event_capture on public.refund_requests;
create trigger refund_event_capture after insert or update on public.refund_requests
  for each row execute function public.capture_refund_event();

create or replace function public.request_order_refund(
  p_order_id uuid,p_order_item_id uuid,p_amount_minor bigint,p_reason text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_buyer uuid:=auth.uid();
  v_order public.orders%rowtype;
  v_payment public.payment_records%rowtype;
  v_item public.order_items%rowtype;
  v_reserved bigint;
  v_item_reserved bigint;
  v_id uuid;
begin
  if v_buyer is null then raise exception 'Authentication required'; end if;
  if p_amount_minor is null or p_amount_minor<=0 then raise exception 'Refund amount must be positive'; end if;
  if length(trim(coalesce(p_reason,'')))<5 or length(trim(p_reason))>1000 then
    raise exception 'Refund reason must be between 5 and 1000 characters';
  end if;
  select * into v_order from public.orders
    where id=p_order_id and customer_id=v_buyer for update;
  if not found then raise exception 'Eligible customer order not found'; end if;
  if v_order.status not in ('paid','processing','completed') then
    raise exception 'Only paid orders may be refunded';
  end if;
  -- The buyer's refund window is inclusive through seven calendar days
  -- after order creation at the same Asia/Dhaka local wall-clock time.
  if timezone('Asia/Dhaka', now()) >
     timezone('Asia/Dhaka', v_order.created_at) + interval '7 days' then
    raise exception 'Refund request deadline has passed';
  end if;
  select * into v_item from public.order_items
    where id=p_order_item_id and order_id=p_order_id;
  if not found then raise exception 'Refund product does not belong to this order'; end if;
  select * into v_payment from public.payment_records
    where order_id=p_order_id and status in ('verified','partially_refunded')
    for update;
  if not found or v_payment.amount_minor<>v_order.total_minor or v_payment.currency<>'BDT' then
    raise exception 'A matching verified BDT payment is required';
  end if;
  select coalesce(sum(requested_amount_minor),0)::bigint into v_item_reserved
    from public.refund_requests
    where order_item_id=p_order_item_id and status in ('requested','approved','settled');
  if p_amount_minor>v_item.line_total_minor-v_item_reserved then
    raise exception 'Refund exceeds remaining refundable amount for this product';
  end if;
  select coalesce(sum(requested_amount_minor),0)::bigint into v_reserved
    from public.refund_requests
    where payment_id=v_payment.id and status in ('requested','approved','settled');
  if p_amount_minor>v_payment.amount_minor-v_reserved then
    raise exception 'Refund exceeds remaining refundable payment balance';
  end if;
  insert into public.refund_requests(order_id,order_item_id,payment_id,buyer_id,requested_amount_minor,reason)
    values(p_order_id,p_order_item_id,v_payment.id,v_buyer,p_amount_minor,trim(p_reason))
    returning id into v_id;
  return v_id;
end $$;
revoke all on function public.request_order_refund(uuid,uuid,bigint,text) from public,anon;
grant execute on function public.request_order_refund(uuid,uuid,bigint,text) to authenticated;

create or replace function public.cancel_order_refund_request(p_refund_id uuid)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.refund_requests
    set status='cancelled',updated_at=now()
    where id=p_refund_id and buyer_id=auth.uid() and status='requested';
  get diagnostics v_count=row_count;
  return v_count=1;
end $$;
revoke all on function public.cancel_order_refund_request(uuid) from public,anon;
grant execute on function public.cancel_order_refund_request(uuid) to authenticated;

create or replace function public.admin_review_order_refund(
  p_refund_id uuid,p_decision text,p_reason text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_refund public.refund_requests%rowtype; v_actor uuid:=auth.uid();
begin
  if v_actor is null or not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_decision is null or p_decision not in ('approve','reject') then raise exception 'Unsupported refund decision'; end if;
  select * into v_refund from public.refund_requests where id=p_refund_id for update;
  if not found or v_refund.status<>'requested' then raise exception 'Requested refund not found'; end if;
  if v_refund.buyer_id=v_actor then raise exception 'Requester cannot review own refund'; end if;
  if p_decision='approve' then
    update public.refund_requests set status='approved',approved_by=v_actor,approved_at=now(),updated_at=now()
      where id=p_refund_id;
  else
    if length(trim(coalesce(p_reason,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
    update public.refund_requests set status='rejected',rejected_by=v_actor,rejected_at=now(),
      rejection_reason=trim(p_reason),updated_at=now() where id=p_refund_id;
  end if;
end $$;
revoke all on function public.admin_review_order_refund(uuid,text,text) from public,anon;
grant execute on function public.admin_review_order_refund(uuid,text,text) to authenticated;

-- Maker-checker evidence must come from a real authenticated admin session.
-- A service-role caller cannot invent the confirmer UUID in a request parameter.
create table if not exists public.refund_settlement_confirmations (
  refund_id uuid primary key references public.refund_requests(id) on delete restrict,
  confirmer_id uuid not null references public.profiles(id) on delete restrict,
  confirmed_at timestamptz not null default now()
);
alter table public.refund_settlement_confirmations enable row level security;
revoke all on public.refund_settlement_confirmations from public,anon,authenticated;
create trigger refund_settlement_confirmations_immutable
  before update or delete on public.refund_settlement_confirmations
  for each row execute function public.reject_refund_history_mutation();
create trigger refund_settlement_confirmations_no_truncate
  before truncate on public.refund_settlement_confirmations
  for each statement execute function public.reject_refund_history_mutation();

create or replace function public.confirm_order_refund_settlement(p_refund_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_refund public.refund_requests%rowtype;
  v_existing uuid;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active admin permission required';
  end if;
  select * into v_refund from public.refund_requests where id=p_refund_id for update;
  if not found or v_refund.status<>'approved' then
    raise exception 'Only an approved refund can be settlement-confirmed';
  end if;
  if v_actor=v_refund.buyer_id or v_actor=v_refund.approved_by then
    raise exception 'A different finance administrator must confirm settlement';
  end if;
  select confirmer_id into v_existing
    from public.refund_settlement_confirmations where refund_id=p_refund_id;
  if found then
    if v_existing=v_actor then return; end if;
    raise exception 'Refund settlement already confirmed by another administrator';
  end if;
  insert into public.refund_settlement_confirmations(refund_id,confirmer_id)
    values(p_refund_id,v_actor);
end $$;
revoke all on function public.confirm_order_refund_settlement(uuid) from public,anon;
grant execute on function public.confirm_order_refund_settlement(uuid) to authenticated;

-- Called only by a trusted backend AFTER the provider confirms the exact refund.
-- A distinct active finance admin must be recorded as the settlement confirmer.
create or replace function public.record_verified_order_refund(
  p_refund_id uuid,p_provider text,p_provider_refund_reference text,
  p_settled_by uuid
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_order_id uuid;
  v_order public.orders%rowtype;
  v_payment public.payment_records%rowtype;
  v_refund public.refund_requests%rowtype;
  v_clearing uuid;
  v_tx uuid;
  v_total_settled bigint;
  v_cumulative bigint;
  v_delta_total bigint;
  v_account_balance bigint;
  v_reserved_payout bigint;
  v_seller_id uuid;
  v_provider text:=trim(coalesce(p_provider,''));
  v_ref text:=trim(coalesce(p_provider_refund_reference,''));
  v_actor uuid;
  v_confirmed_actor uuid;
  v_component record;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted refund backend required'; end if;
  if length(v_provider)<2 or length(v_provider)>40 or length(v_ref)<4 or length(v_ref)>200 then
    raise exception 'Verified provider and refund reference are required';
  end if;
  select confirmer_id into v_confirmed_actor
    from public.refund_settlement_confirmations where refund_id=p_refund_id for update;
  if not found or v_confirmed_actor is null or v_confirmed_actor is distinct from p_settled_by then
    raise exception 'Authenticated finance-admin settlement confirmation is required';
  end if;
  v_actor:=v_confirmed_actor;
  if not exists(
    select 1 from public.profiles p where p.id=v_actor and p.role='admin' and p.is_active=true
  ) then raise exception 'Active settlement administrator evidence is required'; end if;

  select order_id into v_order_id from public.refund_requests where id=p_refund_id;
  if v_order_id is null then raise exception 'Refund request not found'; end if;
  select * into v_order from public.orders where id=v_order_id for update;
  select * into v_refund from public.refund_requests where id=p_refund_id for update;
  select * into v_payment from public.payment_records where id=v_refund.payment_id for update;
  if v_refund.status='settled' then
    if v_refund.provider=p_provider and v_refund.provider_refund_reference=v_ref then return v_refund.id; end if;
    raise exception 'Refund already settled with a different provider reference';
  end if;
  if v_refund.status<>'approved' then raise exception 'Only approved refunds can be settled'; end if;
  if v_refund.approved_by is null or v_refund.approved_by=v_actor or v_refund.buyer_id=v_actor then
    raise exception 'A different finance administrator must confirm refund settlement';
  end if;
  if exists(select 1 from public.refund_requests where provider_refund_reference=v_ref and id<>p_refund_id) then
    raise exception 'Provider refund reference already consumed';
  end if;
  select coalesce(sum(requested_amount_minor),0)::bigint into v_total_settled
    from public.refund_requests where payment_id=v_payment.id and status='settled';
  if v_total_settled+v_refund.requested_amount_minor>v_payment.amount_minor then
    raise exception 'Cumulative refunds exceed captured payment';
  end if;
  v_cumulative:=v_total_settled+v_refund.requested_amount_minor;

  select id into v_clearing from public.ledger_accounts
    where code='1000' and is_active and currency='BDT';
  if v_clearing is null then raise exception 'Payment clearing account is missing'; end if;

  -- Reverse the cumulative pro-rata share of EVERY positive credit component
  -- in the original payment journal. This includes seller payable and any
  -- retained-liability/commission components; never silently leave part of a
  -- captured customer payment unreversed. Largest remainder makes the deltas
  -- add to this exact refund amount in BDT poisha.
  for v_component in
    with original_components as (
      select e.account_id,sum(e.credit_minor)::bigint as original_minor
      from public.ledger_transactions t
      join public.ledger_entries e on e.transaction_id=t.id
      join public.ledger_accounts a on a.id=e.account_id
      where t.reference_type='order_payment' and t.reference_id=v_order_id
        and e.credit_minor>0
      group by e.account_id
    ), base as (
      select account_id,original_minor,
        floor(v_cumulative::numeric*original_minor/v_payment.amount_minor)::bigint as base_minor,
        mod(v_cumulative::numeric*original_minor,v_payment.amount_minor::numeric) as remainder_n
      from original_components
    ), ranked as (
      select account_id,base_minor,remainder_n,
        (v_cumulative-sum(base_minor) over()) as residual,
        row_number() over(order by remainder_n desc,account_id) as remainder_rank
      from base
    ), target as (
      select account_id,base_minor+case when remainder_rank<=residual then 1 else 0 end as target_minor
      from ranked
    ), prior as (
      select account_id,sum(amount_minor)::bigint as prior_minor
      from public.refund_allocations ra
      join public.refund_requests rr on rr.id=ra.refund_id
      where rr.payment_id=v_payment.id and rr.status='settled'
      group by account_id
    )
    select target.account_id,(target.target_minor-coalesce(prior.prior_minor,0))::bigint as delta_minor
    from target left join prior using(account_id)
    where target.target_minor>coalesce(prior.prior_minor,0)
    order by target.account_id
  loop
    select seller_id into v_seller_id from public.ledger_accounts where id=v_component.account_id;
    if v_seller_id is not null then
      perform 1 from public.ledger_accounts where id=v_component.account_id for update;
      select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_account_balance
        from public.ledger_entries where account_id=v_component.account_id;
      select coalesce(sum(amount_minor),0)::bigint into v_reserved_payout
        from public.seller_payout_requests
        where seller_id=v_seller_id and status in ('requested','approved');
      if v_reserved_payout>0 and v_account_balance-v_component.delta_minor<v_reserved_payout then
        raise exception 'Refund would consume funds reserved for an unpaid seller payout; cancel or reject that payout first';
      end if;
    end if;
    insert into public.refund_allocations(refund_id,account_id,amount_minor)
      values(p_refund_id,v_component.account_id,v_component.delta_minor);
  end loop;

  select coalesce(sum(amount_minor),0)::bigint into v_delta_total
    from public.refund_allocations where refund_id=p_refund_id;
  if v_delta_total<>v_refund.requested_amount_minor then
    raise exception 'Refund component allocation does not equal verified refund amount';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
    values('order_refund',p_refund_id,'Provider-confirmed refund '||v_ref, v_actor)
    returning id into v_tx;
  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
    select v_tx,account_id,amount_minor,0
    from public.refund_allocations where refund_id=p_refund_id;
  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
    values(v_tx,v_clearing,0,v_refund.requested_amount_minor);
  if not public.ledger_transaction_is_balanced(v_tx) then
    raise exception 'Refund journal is not balanced';
  end if;

  update public.refund_requests set status='settled',provider=v_provider,
    provider_refund_reference=v_ref,settled_by=v_actor,settled_at=now(),updated_at=now()
    where id=p_refund_id;
  if v_total_settled+v_refund.requested_amount_minor=v_payment.amount_minor then
    update public.payment_records set status='refunded' where id=v_payment.id;
    -- Keep the order lifecycle consistent with the fully-refunded payment.
    -- The existing order status trigger writes an immutable status event.
    perform set_config('app.order_status_note',
      'Provider-confirmed full refund '||v_ref,true);
    update public.orders set status='refunded',updated_at=now()
      where id=v_order.id;
  else
    update public.payment_records set status='partially_refunded' where id=v_payment.id;
  end if;
  return p_refund_id;
end $$;
revoke all on function public.record_verified_order_refund(uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function public.record_verified_order_refund(uuid,text,text,uuid) to service_role;


-- Product-level entitlement: a settled refund revokes only the refunded order item.
create or replace function public.get_entitled_product_file(p_product_id uuid)
returns table(bucket_id text,object_path text,original_name text,mime_type text,byte_size bigint)
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  return query
  select f.bucket_id,f.object_path,f.original_name,f.mime_type,f.byte_size
  from public.product_files f
  join public.products p on p.id=f.product_id
  join public.profiles seller_profile on seller_profile.id=p.seller_id
  where f.product_id=p_product_id and p.delivery_type='digital_file'
    and p.status='published' and seller_profile.role='seller' and seller_profile.is_active=true
    and exists (
      select 1 from public.orders o
      join public.order_items oi on oi.order_id=o.id
      join public.payment_records pr on pr.order_id=o.id
      where o.customer_id=auth.uid() and o.status in ('paid','processing','completed')
        and pr.status in ('verified','partially_refunded')
        and pr.amount_minor=o.total_minor and pr.currency=o.currency
        and oi.product_id=p_product_id
        and not exists (
          select 1 from public.refund_requests rr
          where rr.order_item_id=oi.id and rr.status='settled'
        )
    );
  if not found then raise exception 'No current product-level paid entitlement or file available'; end if;
end $$;
revoke all on function public.get_entitled_product_file(uuid) from public,anon;
grant execute on function public.get_entitled_product_file(uuid) to authenticated;


-- Storage's scoped SECURITY DEFINER helper must enforce the same product-level
-- refund rule as the metadata RPC. A settled refund blocks only that order item.
create or replace function public.can_read_digital_product_file(p_product_folder text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $storage$
declare
  v_product_id uuid;
begin
  if auth.uid() is null or p_product_folder is null then return false; end if;
  begin
    v_product_id := p_product_folder::uuid;
  exception when invalid_text_representation then
    return false;
  end;

  return exists (
    select 1
    from public.orders o
    join public.order_items oi on oi.order_id=o.id
    join public.payment_records pr on pr.order_id=o.id
    join public.products p on p.id=oi.product_id
    join public.profiles seller_profile on seller_profile.id=p.seller_id
    where o.customer_id=auth.uid()
      and o.status in ('paid','processing','completed')
      and pr.status in ('verified','partially_refunded')
      and pr.amount_minor=o.total_minor
      and pr.currency=o.currency
      and p.id=v_product_id
      and p.delivery_type='digital_file'
      and p.status='published'
      and seller_profile.role='seller'
      and seller_profile.is_active=true
      and not exists (
        select 1 from public.refund_requests rr
        where rr.order_item_id=oi.id and rr.status='settled'
      )
  );
end $storage$;
revoke all on function public.can_read_digital_product_file(text) from public,anon;
grant execute on function public.can_read_digital_product_file(text) to authenticated;

commit;
