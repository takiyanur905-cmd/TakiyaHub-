\set ON_ERROR_STOP on
-- Disposable PostgreSQL runtime coverage for item-level refund request RPC.
-- Fixture order/payment is created by full_schema_payment_earning_runtime.sql.
do $$
declare
  v_payment uuid;
  v_item_a uuid;
  v_item_b uuid;
  v_refund uuid;
  v_payload jsonb;
  v_total bigint;
  v_seller_count integer;
begin
  select id into v_payment from public.payment_records
   where order_id='71000000-0000-0000-0000-000000000001';
  select id into v_item_a from public.order_items
   where order_id='71000000-0000-0000-0000-000000000001'
   order by id limit 1;
  select id into v_item_b from public.order_items
   where order_id='71000000-0000-0000-0000-000000000001'
   order by id offset 1 limit 1;
  if v_payment is null or v_item_a is null or v_item_b is null then
    raise exception 'Refund item allocation fixtures are incomplete';
  end if;
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
  v_payload:=jsonb_build_array(
    jsonb_build_object('order_item_id',v_item_a,'amount_minor',2500),
    jsonb_build_object('order_item_id',v_item_b,'amount_minor',2500)
  );
  v_refund:=public.request_order_refund_items(v_payment,v_payload,'Item-level partial refund test');
  select sum(amount_minor)::bigint into v_total
    from public.refund_request_items where refund_request_id=v_refund;
  if v_total<>5000 or
     (select amount_minor from public.refund_requests where id=v_refund)<>5000 then
    raise exception 'Item allocation sum does not equal refund request amount';
  end if;
  if (select count(*) from public.refund_request_items where refund_request_id=v_refund)<>2 then
    raise exception 'Expected two item allocation rows';
  end if;
  if (select count(distinct seller_id) from public.refund_request_items
       where refund_request_id=v_refund)<>2
     or (select count(*) from (
       select seller_id,sum(amount_minor) as seller_refund_minor
       from public.refund_request_items
       where refund_request_id=v_refund
       group by seller_id
     ) seller_allocations where seller_refund_minor<>2500)<>0 then
    raise exception 'Item allocations do not aggregate to the exact per-seller refund gross';
  end if;
  if exists(select 1 from public.refund_request_items rri
    join public.order_items oi on oi.id=rri.order_item_id
    where rri.refund_request_id=v_refund and rri.seller_id<>oi.seller_id) then
    raise exception 'Seller snapshot does not match immutable order item seller';
  end if;
  select count(*)::integer,coalesce(sum(seller_net_reversal_minor),0)::bigint
    into v_seller_count,v_total
    from public.calculate_refund_item_seller_net_deltas(v_refund);
  if v_seller_count<>2 or v_total<>5000
     or (select count(*) from public.calculate_refund_item_seller_net_deltas(v_refund)
         where seller_net_reversal_minor<>2500)<>0 then
    raise exception 'Internal item-level Seller NET reversal calculator returned incorrect per-seller deltas';
  end if;

  begin
    perform public.request_order_refund_items(v_payment,
      jsonb_build_array(jsonb_build_object('order_item_id',v_item_a,'amount_minor',7502)),
      'Over remaining line amount');
    raise exception 'Over-allocation unexpectedly succeeded';
  exception when others then
    if sqlerrm='Over-allocation unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%remaining refundable line value%' then raise; end if;
  end;

  begin
    perform public.request_order_refund_items(v_payment,
      jsonb_build_array(
        jsonb_build_object('order_item_id',v_item_a,'amount_minor',1),
        jsonb_build_object('order_item_id',v_item_a,'amount_minor',1)
      ),'Duplicate item allocation');
    raise exception 'Duplicate item allocation unexpectedly succeeded';
  exception when others then
    if sqlerrm='Duplicate item allocation unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%Duplicate order item allocations%' then raise; end if;
  end;

  if has_function_privilege('anon',
       'public.request_order_refund(uuid,bigint,text)','execute')
     or has_function_privilege('authenticated',
       'public.request_order_refund(uuid,bigint,text)','execute') then
    raise exception 'Legacy amount-only refund API remains executable by browser roles';
  end if;
end $$;

select 'item-level refund request runtime checks passed' as result;
