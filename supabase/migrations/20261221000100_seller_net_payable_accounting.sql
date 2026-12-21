-- Forward-only correction for the owner-approved Seller NET accounting policy.
-- orders.commission_minor / p_commission_minor is the TOTAL Seller NET payable,
-- not Marketplace revenue. The residual remains an unclassified liability.
-- Apply after canonical Marketplace migrations 001-012. Do not enable a payment
-- provider until signed webhook verification and refund lifecycle are released.

begin;

insert into public.ledger_accounts(code,name,account_type,currency,is_active)
values(
  '2200',
  'Marketplace Retained Amount - Pending Classification',
  'liability',
  'BDT',
  true
)
on conflict(code) do nothing;

do $$
begin
  if not exists (
    select 1 from public.ledger_accounts
     where code='2200'
       and account_type='liability'
       and currency='BDT'
       and is_active=true
  ) then
    raise exception 'Ledger account code 2200 is occupied or inactive with an incompatible definition';
  end if;
end $$;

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

revoke all on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)
  from public,anon,authenticated;
grant execute on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)
  to service_role;

commit;
