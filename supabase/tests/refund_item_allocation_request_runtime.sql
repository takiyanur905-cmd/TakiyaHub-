\set ON_ERROR_STOP on
-- Use a dedicated paid order: the preceding main-schema refund lifecycle test
-- intentionally settles the original payment fixture to 'refunded'.
insert into public.orders(
  id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor
) values (
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10',
  '21000000-0000-0000-0000-000000000001',
  'pending_payment','BDT',20001,0,20001
);
insert into public.order_items(
  order_id,product_id,seller_id,product_title_snapshot,
  unit_price_minor,quantity,line_total_minor,delivery_type_snapshot,seller_net_minor
) values
 (
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10',
  '72000000-0000-0000-0000-000000000001',
  '11000000-0000-0000-0000-000000000001',
  'Seller A item refund fixture',10001,1,10001,'service',10001
 ),
 (
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10',
  '72000000-0000-0000-0000-000000000002',
  '11000000-0000-0000-0000-000000000002',
  'Seller B item refund fixture',10000,1,10000,'service',10000
 );
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10',
  'test-provider','PAYMENT-ITEM-REFUND-0005',20001,20001,'BDT'
);
reset role;

-- Disposable PostgreSQL runtime coverage for item-level refund request RPC.
-- This test creates its own paid fixture so earlier refund lifecycle tests cannot settle it.
do $$
declare
  v_payment uuid;
  v_item_a uuid;
  v_item_b uuid;
  v_refund uuid;
  v_payload jsonb;
  v_total bigint;
  v_seller_count integer;
  v_delta_seller uuid;
  v_delta_minor bigint;
begin
  select id into v_payment from public.payment_records
   where order_id='7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10';
  select id into v_item_a from public.order_items
   where order_id='7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10'
   order by id limit 1;
  select id into v_item_b from public.order_items
   where order_id='7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10'
   order by id offset 1 limit 1;
  if v_payment is null or v_item_a is null or v_item_b is null then
    raise exception 'Refund item allocation fixtures are incomplete';
  end if;
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
  -- A single request spanning two products must fail; the buyer must submit
  -- one request per order item, even when both items belong to one checkout.
  v_payload:=jsonb_build_array(
    jsonb_build_object('order_item_id',v_item_a,'amount_minor',2500),
    jsonb_build_object('order_item_id',v_item_b,'amount_minor',2500)
  );
  begin
    perform public.request_order_refund_items(v_payment,v_payload,'Cross-item request must fail');
    raise exception 'Multi-item refund request unexpectedly succeeded';
  exception when others then
    if sqlerrm='Multi-item refund request unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%exactly one order item%' then raise; end if;
  end;

  -- Separate requests for the two products succeed independently.
  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_a,'amount_minor',2500)),
    'First product partial refund');
  select sum(amount_minor)::bigint into v_total
    from public.refund_request_items where refund_request_id=v_refund;
  if v_total<>2500 or
     (select count(*) from public.refund_request_items where refund_request_id=v_refund)<>1
     or (select amount_minor from public.refund_requests where id=v_refund)<>2500 then
    raise exception 'First product refund request does not contain exactly its own allocation';
  end if;
  select seller_id,seller_net_reversal_minor into v_delta_seller,v_delta_minor
    from public.calculate_refund_item_seller_net_deltas(v_refund);
  if v_delta_seller is distinct from
       (select seller_id from public.order_items where id=v_item_a)
     or v_delta_minor<>2500 then
    raise exception 'First product Seller NET ledger attribution is incorrect: seller %, delta %',
      v_delta_seller,v_delta_minor;
  end if;

  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_b,'amount_minor',2500)),
    'Second product partial refund');
  select sum(amount_minor)::bigint into v_total
    from public.refund_request_items where refund_request_id=v_refund;
  if v_total<>2500 or
     (select count(*) from public.refund_request_items where refund_request_id=v_refund)<>1
     or (select amount_minor from public.refund_requests where id=v_refund)<>2500 then
    raise exception 'Second product refund request does not contain exactly its own allocation';
  end if;
  select seller_id,seller_net_reversal_minor into v_delta_seller,v_delta_minor
    from public.calculate_refund_item_seller_net_deltas(v_refund);
  if v_delta_seller is distinct from
       (select seller_id from public.order_items where id=v_item_b)
     or v_delta_seller is not distinct from
       (select seller_id from public.order_items where id=v_item_a)
     or v_delta_minor<>2500 then
    raise exception 'Second product Seller NET ledger attribution leaked across sellers: seller %, delta %',
      v_delta_seller,v_delta_minor;
  end if;

  if exists(select 1 from public.refund_request_items rri
    join public.order_items oi on oi.id=rri.order_item_id
    where rri.seller_id<>oi.seller_id) then
    raise exception 'Seller snapshot does not match immutable order item seller';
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
    if sqlerrm not like '%Duplicate order item allocations are not allowed%' then raise; end if;
  end;

  if has_function_privilege('anon',
       'public.request_order_refund(uuid,bigint,text)','execute')
     or has_function_privilege('authenticated',
       'public.request_order_refund(uuid,bigint,text)','execute') then
    raise exception 'Legacy amount-only refund API remains executable by browser roles';
  end if;
  -- Refund completion must remain disabled at the database boundary until
  -- maker-checker, item-level ledger posting, and provider execution are released.
  if has_function_privilege('anon',
       'public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('authenticated',
       'public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('service_role',
       'public.admin_complete_order_refund(uuid,text,text,text)','execute') then
    raise exception 'A client or service role can execute disabled refund completion';
  end if;
  begin
    perform public.admin_complete_order_refund(
      '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10',
      'test-provider-reference','test-proof-reference',
      'Attempt to verify disabled completion remains fail-closed'
    );
    raise exception 'Disabled refund completion unexpectedly succeeded';
  exception when others then
    if sqlerrm='Disabled refund completion unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%Refund completion is disabled until item-level Seller NET reversal%' then
      raise;
    end if;
  end;

end $$;

select 'item-level refund request runtime checks passed' as result;
