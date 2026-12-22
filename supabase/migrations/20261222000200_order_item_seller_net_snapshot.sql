-- Per-order-item Seller NET snapshot.
-- Forward-only; preserve the current initial zero-commission policy.
-- This migration does not enable refunds, payment providers, or money movement.

begin;

alter table public.order_items
  add column if not exists seller_net_minor bigint;

alter table public.order_items
  drop constraint if exists order_items_seller_net_minor_valid;
alter table public.order_items
  add constraint order_items_seller_net_minor_valid
  check (
    seller_net_minor is null
    or (seller_net_minor >= 0 and seller_net_minor <= line_total_minor)
  );

-- Backfill only when every historical paid order has verified payment evidence
-- and its seller-level ledger credits exactly reconcile to its item gross under
-- the existing 0% Seller NET policy. Any ambiguity aborts the entire migration.
do $$
begin
  if exists (
    select 1
      from public.orders o
     where o.status in ('paid','processing','completed','refunded')
       and (
         not exists (
           select 1 from public.payment_records pr
            where pr.order_id=o.id and pr.status in ('verified','partially_refunded','refunded')
         )
         or not exists (
           select 1 from public.ledger_transactions lt
            where lt.reference_type='order_payment'
              and lt.reference_id=o.id
         )
         or not exists (
           select 1 from public.order_items oi where oi.order_id=o.id
         )
         or exists (
           with item_totals as (
             select seller_id,sum(line_total_minor)::bigint as seller_gross
               from public.order_items
              where order_id=o.id
              group by seller_id
           )
           select 1
             from item_totals it
             left join public.ledger_transactions lt
               on lt.reference_type='order_payment'
              and lt.reference_id=o.id
             left join public.ledger_accounts la
               on la.seller_id=it.seller_id
              and la.account_type='liability'
              and la.currency='BDT'
             left join public.ledger_entries le
               on le.transaction_id=lt.id
              and le.account_id=la.id
            group by it.seller_id,it.seller_gross
           having coalesce(sum(le.credit_minor-le.debit_minor),0)
                  <> it.seller_gross
         )
       )
  ) then
    raise exception 'Paid-order Seller NET backfill is ambiguous; reconcile payment and seller ledger history first';
  end if;
end $$;

update public.order_items oi
   set seller_net_minor=oi.line_total_minor
  from public.orders o
 where o.id=oi.order_id
   and o.status in ('paid','processing','completed','refunded')
   and oi.seller_net_minor is null;

create or replace function public.guard_order_item_seller_net_snapshot()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_order_status public.order_status;
begin
  if tg_op='INSERT' then
    if new.seller_net_minor is not null then
      raise exception 'Seller NET snapshots are written only by trusted payment posting';
    end if;
    return new;
  end if;

  if old.seller_net_minor is not null then
    if new.seller_net_minor is distinct from old.seller_net_minor
       or new.order_id is distinct from old.order_id
       or new.seller_id is distinct from old.seller_id
       or new.line_total_minor is distinct from old.line_total_minor then
      raise exception 'Order item Seller NET snapshot is immutable';
    end if;
  elsif new.seller_net_minor is not null then
    select status into v_order_status
      from public.orders
     where id=new.order_id
     for update;

    if v_order_status is distinct from 'pending_payment'::public.order_status then
      raise exception 'Seller NET snapshot can only be written before order payment';
    end if;

    if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
      raise exception 'Trusted payment backend required to write Seller NET snapshot';
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_order_item_seller_net_snapshot()
  from public,anon,authenticated;
drop trigger if exists order_item_seller_net_snapshot_guard on public.order_items;
create trigger order_item_seller_net_snapshot_guard
before insert or update on public.order_items
for each row execute function public.guard_order_item_seller_net_snapshot();

create or replace function public.record_verified_order_payment(
  p_order_id uuid,
  p_provider text,
  p_provider_reference text,
  p_amount_minor bigint,
  p_commission_minor bigint,
  p_currency text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_tx_id uuid;
  v_clearing uuid;
  v_retained uuid;
  v_seller record;
  v_seller_account uuid;
  v_seller_count integer;
  v_seller_net_allocated bigint := 0;
  v_seller_gross bigint;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;

  if p_provider is null or p_provider_reference is null
     or p_amount_minor is null or p_commission_minor is null or p_currency is null
     or length(trim(coalesce(p_provider,''))) < 2
     or length(trim(coalesce(p_provider_reference,''))) < 3
     or upper(trim(p_currency)) <> 'BDT'
     or p_amount_minor <= 0
     or p_commission_minor < 0
     or p_commission_minor > p_amount_minor then
    raise exception 'Invalid verified payment or Seller NET details';
  end if;

  if p_commission_minor <> p_amount_minor then
    raise exception 'Initial zero-commission policy requires total Seller NET to equal captured amount';
  end if;

  select * into v_order
    from public.orders
   where id=p_order_id
   for update;

  if not found then raise exception 'Order not found'; end if;

  if v_order.status='paid' then
    select id into v_payment_id
      from public.payment_records
     where order_id=p_order_id
       and status='verified'
       and provider=trim(p_provider)
       and provider_reference=trim(p_provider_reference)
       and amount_minor=p_amount_minor
       and currency=upper(trim(p_currency))::char(3)
       and v_order.commission_minor=p_commission_minor;

    if v_payment_id is not null then return v_payment_id; end if;

    if exists(
      select 1 from public.payment_records
       where order_id=p_order_id
         and status='verified'
         and provider=trim(p_provider)
         and provider_reference=trim(p_provider_reference)
    ) then
      raise exception 'Payment retry details do not match the original verified record';
    end if;

    raise exception 'Order already paid with a different payment reference';
  end if;

  if v_order.status <> 'pending_payment' then
    raise exception 'Order is not awaiting payment';
  end if;

  if p_amount_minor <> v_order.total_minor
     or p_commission_minor > p_amount_minor
     or upper(trim(p_currency)) <> v_order.currency::text then
    raise exception 'Verified amount, currency, or Seller NET does not match order';
  end if;

  select count(*) into v_seller_count
    from (
      select seller_id
        from public.order_items
       where order_id=p_order_id
       group by seller_id
    ) sellers;

  if v_seller_count=0 then raise exception 'Order has no seller line items'; end if;

  select coalesce(sum(line_total_minor),0)::bigint
    into v_seller_gross
    from public.order_items
   where order_id=p_order_id;

  if v_seller_gross <> v_order.subtotal_minor
     or v_order.total_minor <> v_order.subtotal_minor
     or v_order.currency <> 'BDT' then
    raise exception 'Order totals do not reconcile with its BDT line items';
  end if;

  select id into v_clearing
    from public.ledger_accounts
   where code='1000'
     and account_type='asset'
     and currency='BDT'
     and is_active=true;

  select id into v_retained
    from public.ledger_accounts
   where code='2200'
     and account_type='liability'
     and currency='BDT'
     and is_active=true;

  if v_clearing is null or v_retained is null then
    raise exception 'Required clearing or retained-liability ledger account is missing';
  end if;

  insert into public.payment_records(
    order_id,provider,provider_reference,amount_minor,currency,status
  )
  values(
    p_order_id,trim(p_provider),trim(p_provider_reference),
    p_amount_minor,'BDT','verified'
  )
  returning id into v_payment_id;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values(
    'order_payment',
    p_order_id,
    'Verified customer payment; Seller NET payable and retained liability',
    null
  )
  returning id into v_tx_id;

  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
  values(v_tx_id,v_clearing,p_amount_minor,0);

  -- Allocate the TOTAL Seller NET (p_commission_minor) by each seller's gross
  -- line value. Largest remainders receive residual minor units; seller UUID
  -- is the deterministic tie-break. No Seller NET is recognized as income.
  for v_seller in
    with seller_gross as (
      select seller_id,sum(line_total_minor)::bigint as gross
        from public.order_items
       where order_id=p_order_id
       group by seller_id
    ),
    base_shares as (
      select seller_id,gross,
             floor(p_commission_minor::numeric*gross/v_order.subtotal_minor)::bigint as base_net,
             mod(p_commission_minor::numeric*gross,v_order.subtotal_minor::numeric) as remainder_numerator
        from seller_gross
    ),
    ranked_shares as (
      select seller_id,gross,base_net,
             (p_commission_minor::numeric-sum(base_net) over ()) as residual_minor_units,
             row_number() over (order by remainder_numerator desc,seller_id) as remainder_rank
        from base_shares
    )
    select seller_id,gross,
           base_net + case when remainder_rank<=residual_minor_units then 1 else 0 end as seller_net_minor
      from ranked_shares
     order by seller_id
  loop
    if v_seller.seller_net_minor<0 or v_seller.seller_net_minor>v_seller.gross then
      raise exception 'Allocated Seller NET exceeds seller gross';
    end if;

    insert into public.ledger_accounts(code,name,account_type,currency,seller_id)
    values(
      'SELLER-'||v_seller.seller_id::text,
      'Seller Payable - '||v_seller.seller_id::text,
      'liability',
      'BDT',
      v_seller.seller_id
    )
    on conflict(seller_id) where seller_id is not null
    do update set is_active=true
      where public.ledger_accounts.account_type='liability'
        and public.ledger_accounts.currency='BDT'
    returning id into v_seller_account;

    if v_seller_account is null then
      raise exception 'Seller payable account is missing or has an incompatible account type';
    end if;

    if v_seller.seller_net_minor>0 then
      insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
      values(v_tx_id,v_seller_account,0,v_seller.seller_net_minor);
    end if;

    v_seller_net_allocated := v_seller_net_allocated + v_seller.seller_net_minor;
  end loop;

  if v_seller_net_allocated <> p_commission_minor then
    raise exception 'Allocated Seller NET does not equal the approved total';
  end if;

  -- Persist the exact per-item Seller NET snapshot under the current 0% policy.
  -- The seller-level journal above must reconcile to the sum of these item values.
  if exists (
    select 1 from public.order_items
     where order_id=p_order_id and seller_net_minor is not null
  ) then
    raise exception 'Order item Seller NET snapshot already exists before payment';
  end if;

  if exists (
    with item_totals as (
      select seller_id,sum(line_total_minor)::bigint as seller_gross
        from public.order_items
       where order_id=p_order_id
       group by seller_id
    )
    select 1
      from item_totals it
      left join public.ledger_accounts la
        on la.seller_id=it.seller_id
       and la.account_type='liability'
       and la.currency='BDT'
      left join public.ledger_entries le
        on le.account_id=la.id
       and le.transaction_id=v_tx_id
     group by it.seller_id,it.seller_gross
    having coalesce(sum(le.credit_minor-le.debit_minor),0)
           <> it.seller_gross
  ) then
    raise exception 'Per-seller ledger does not reconcile to item Seller NET snapshots';
  end if;

  update public.order_items
     set seller_net_minor=line_total_minor
   where order_id=p_order_id
     and seller_net_minor is null;

  if exists (
    select 1 from public.order_items
     where order_id=p_order_id and seller_net_minor is null
  ) then
    raise exception 'One or more order items are missing Seller NET snapshots';
  end if;

  -- The residual is intentionally a liability pending fee/tax/shipping
  -- classification; it is NOT Marketplace income or commission revenue.
  if p_amount_minor-p_commission_minor>0 then
    insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
    values(v_tx_id,v_retained,0,p_amount_minor-p_commission_minor);
  end if;

  if not public.ledger_transaction_is_balanced(v_tx_id) then
    raise exception 'Seller NET payment journal is not balanced';
  end if;

  update public.orders
     set status='paid',
         commission_minor=p_commission_minor,
         updated_at=now()
   where id=p_order_id;

  return v_payment_id;
end $$;

commit;
