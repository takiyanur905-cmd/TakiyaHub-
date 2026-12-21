-- ROLLBACK COMPENSATION for Live migration 20261221080816.
-- Captured from primary project botosranvfrifjfudbtc before migration.
-- Apply ONLY if the migration must be reverted and after checking no payment
-- was posted through the new function. Migration history remains applied.
-- This restores the previous RPC definition and removes only the newly-added
-- unreferenced 2200 liability account. It does not reverse any posted ledger data.

begin;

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
as $function$
declare
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_tx_id uuid;
  v_clearing uuid;
  v_commission_account uuid;
  v_seller record;
  v_seller_account uuid;
  v_seller_count integer;
  v_seller_commission bigint;
  v_seller_gross bigint;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;
  if p_provider is null or p_provider_reference is null
     or p_amount_minor is null or p_commission_minor is null or p_currency is null
     or length(trim(coalesce(p_provider,''))) < 2
     or length(trim(coalesce(p_provider_reference,''))) < 3
     or upper(trim(p_currency)) <> 'BDT'
     or p_amount_minor <= 0 or p_commission_minor < 0 then
    raise exception 'Invalid verified payment details';
  end if;

  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if v_order.status='paid' then
    select id into v_payment_id from public.payment_records
     where order_id=p_order_id and status='verified'
       and provider=p_provider and provider_reference=p_provider_reference
       and amount_minor=p_amount_minor and currency=upper(trim(p_currency))::char(3);
    if v_payment_id is not null then return v_payment_id; end if;
    if exists(select 1 from public.payment_records
      where order_id=p_order_id and status='verified'
        and provider=p_provider and provider_reference=p_provider_reference) then
      raise exception 'Payment retry details do not match the original verified record';
    end if;
    raise exception 'Order already paid with a different payment reference';
  end if;
  if v_order.status <> 'pending_payment' then raise exception 'Order is not awaiting payment'; end if;
  if p_amount_minor <> v_order.total_minor or p_commission_minor > p_amount_minor then
    raise exception 'Verified amount or commission does not match order';
  end if;

  insert into public.payment_records(order_id,provider,provider_reference,amount_minor,currency,status)
  values(p_order_id,trim(p_provider),trim(p_provider_reference),p_amount_minor,'BDT','verified')
  returning id into v_payment_id;

  select id into v_clearing from public.ledger_accounts where code='1000' and is_active;
  select id into v_commission_account from public.ledger_accounts where code='4000' and is_active;
  if v_clearing is null or v_commission_account is null then
    raise exception 'Required ledger accounts are missing or inactive';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values('order_payment',p_order_id,'Verified payment for order '||v_order.order_number,null)
  returning id into v_tx_id;

  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
  values(v_tx_id,v_clearing,p_amount_minor,0);

  select count(*) into v_seller_count
  from (select seller_id from public.order_items where order_id=p_order_id group by seller_id) s;
  if v_seller_count=0 then raise exception 'Order has no line items'; end if;
  select coalesce(sum(line_total_minor),0)::bigint into v_seller_gross
  from public.order_items where order_id=p_order_id;
  if v_seller_gross <> v_order.subtotal_minor or v_order.total_minor <> v_order.subtotal_minor then
    raise exception 'Order totals do not reconcile with its line items';
  end if;

  for v_seller in
    with seller_gross as (
      select seller_id,sum(line_total_minor)::bigint as gross
      from public.order_items where order_id=p_order_id group by seller_id
    ),
    base_shares as (
      select seller_id,gross,
             floor(p_commission_minor::numeric*gross/v_order.subtotal_minor)::bigint as base_commission,
             mod(p_commission_minor::numeric*gross,v_order.subtotal_minor::numeric) as remainder_numerator
      from seller_gross
    ),
    ranked_shares as (
      select seller_id,gross,base_commission,
             (p_commission_minor::numeric-sum(base_commission) over ()) as residual_minor_units,
             row_number() over (order by remainder_numerator desc,seller_id) as remainder_rank
      from base_shares
    )
    select seller_id,gross,
           base_commission + case when remainder_rank<=residual_minor_units then 1 else 0 end as commission_minor
    from ranked_shares order by seller_id
  loop
    v_seller_gross := v_seller.gross;
    v_seller_commission := v_seller.commission_minor;
    if v_seller_commission<0 or v_seller_commission>v_seller_gross then
      raise exception 'Allocated seller commission exceeds seller gross';
    end if;

    insert into public.ledger_accounts(code,name,account_type,seller_id)
    values('SELLER-'||v_seller.seller_id::text,'Seller payable '||v_seller.seller_id::text,'liability',v_seller.seller_id)
    on conflict(seller_id) where seller_id is not null do update set is_active=true
    returning id into v_seller_account;

    if v_seller_gross-v_seller_commission > 0 then
      insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
      values(v_tx_id,v_seller_account,0,v_seller_gross-v_seller_commission);
    end if;
  end loop;

  if p_commission_minor > 0 then
    insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
    values(v_tx_id,v_commission_account,0,p_commission_minor);
  end if;

  if not public.ledger_transaction_is_balanced(v_tx_id) then
    raise exception 'Ledger journal is not balanced';
  end if;

  update public.orders set status='paid',commission_minor=p_commission_minor,updated_at=now()
   where id=p_order_id;
  return v_payment_id;
end
$function$;

revoke all on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)
  from public,anon,authenticated;
grant execute on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)
  to service_role;

do $$
begin
  if exists (
    select 1 from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
    where a.code='2200'
  ) then
    raise exception 'Cannot remove account 2200: ledger entries reference it';
  end if;
  delete from public.ledger_accounts
   where code='2200'
     and account_type='liability'
     and currency='BDT'
     and seller_id is null;
end $$;

commit;
