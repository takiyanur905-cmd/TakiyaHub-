\set ON_ERROR_STOP on
-- Disposable PostgreSQL runtime coverage for item-level refund request RPC.
-- Fixture order/payment is created by full_schema_payment_earning_runtime.sql.
do $$
declare
  v_payment uuid;
  v_item_a uuid;
  v_item_b uuid;
  v_item_c uuid;
  v_item_d uuid;
  v_item_e uuid;
  v_refund uuid;
  v_refund_b uuid;
  v_payload jsonb;
  v_total bigint;
  v_seller_count integer;
  v_expected_reversal bigint;
  v_line_total bigint;
  v_prior_refund uuid;
  v_next_refund uuid;
  v_admin uuid;
begin
  select id into v_payment from public.payment_records
   where order_id='71000000-0000-0000-0000-000000000001';
  select id into v_item_a from public.order_items
   where order_id='71000000-0000-0000-0000-000000000001'
     and seller_id='11000000-0000-0000-0000-000000000001'
   order by created_at,id limit 1;
  select id into v_item_b from public.order_items
   where order_id='71000000-0000-0000-0000-000000000001'
     and seller_id='11000000-0000-0000-0000-000000000002'
   order by created_at,id limit 1;
  if v_payment is null or v_item_a is null or v_item_b is null then
    raise exception 'Refund item allocation fixtures are incomplete';
  end if;
  -- Add separate, unused lines for payment-cap coverage and multi-seller NET
  -- coverage. Start exception-review service lines before any refund request.
  insert into public.products(
    id,seller_id,title,slug,summary,description,category,price_minor,
    currency,delivery_type,status
  ) values (
    '72000000-0000-0000-0000-000000000005',
    '11000000-0000-0000-0000-000000000001',
    'Second Seller A cap service','refund-seller-a-cap-second',
    'Refund runtime fixture','Refund runtime fixture description',
    'test',7501,'BDT','service','published'
  );
  insert into public.products(
    id,seller_id,title,slug,summary,description,category,price_minor,
    currency,delivery_type,status
  ) values (
    '72000000-0000-0000-0000-000000000004',
    '11000000-0000-0000-0000-000000000002',
    'Second Seller B service','refund-seller-b-second',
    'Refund runtime fixture','Refund runtime fixture description',
    'test',1000,'BDT','service','published'
  );
  insert into public.order_items(
    order_id,product_id,seller_id,product_title_snapshot,
    unit_price_minor,quantity,line_total_minor,delivery_type_snapshot
  ) values(
    '71000000-0000-0000-0000-000000000001',
    '72000000-0000-0000-0000-000000000003',
    '11000000-0000-0000-0000-000000000001',
    'Additional adversarial refund-cap line',7501,1,7501,'service'
  ) returning id into v_item_c;
  insert into public.order_items(
    order_id,product_id,seller_id,product_title_snapshot,
    unit_price_minor,quantity,line_total_minor,delivery_type_snapshot
  ) values (
    '71000000-0000-0000-0000-000000000001',
    '72000000-0000-0000-0000-000000000005',
    '11000000-0000-0000-0000-000000000001',
    'Second Seller A cap service',7501,1,7501,'service'
  ) returning id into v_item_e;
  insert into public.order_items(
    order_id,product_id,seller_id,product_title_snapshot,
    unit_price_minor,quantity,line_total_minor,delivery_type_snapshot
  ) values (
    '71000000-0000-0000-0000-000000000001',
    '72000000-0000-0000-0000-000000000004',
    '11000000-0000-0000-0000-000000000002',
    'Second Seller B service',1000,1,1000,'service'
  ) returning id into v_item_d;

  -- Mark seller A's two services as started. Those items must be exception-review;
  -- seller B's untouched service remains standard-eligible.
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',true);
  perform public.seller_record_service_event(v_item_a,'started','Refund eligibility test start',null);
  perform public.seller_record_service_event(v_item_c,'started','Refund eligibility test start',null);
  perform public.seller_record_service_event(v_item_e,'started','Payment-cap test start',null);
  perform set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',true);
  perform public.seller_record_service_event(v_item_d,'started','Multi-seller NET test start',null);

  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
  begin
    perform public.request_order_refund_items(v_payment,
      jsonb_build_array(
        jsonb_build_object('order_item_id',v_item_a,'amount_minor',100),
        jsonb_build_object('order_item_id',v_item_b,'amount_minor',100)
      ),'Mixed eligibility must be rejected');
    raise exception 'Mixed standard and exception allocation unexpectedly succeeded';
  exception when others then
    if sqlerrm='Mixed standard and exception allocation unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%exactly one order item%' then raise; end if;
  end;
  begin
    perform public.request_order_refund_items(v_payment,
      jsonb_build_array(
        jsonb_build_object('order_item_id',v_item_a,'amount_minor',100),
        jsonb_build_object('order_item_id',v_item_c,'amount_minor',100)
      ),'Two exception-review products still require separate requests');
    raise exception 'Same-class multi-product refund request unexpectedly succeeded';
  exception when others then
    if sqlerrm='Same-class multi-product refund request unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%exactly one order item%' then raise; end if;
  end;

  -- Separate requests preserve the per-item eligibility class.
  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_b,'amount_minor',2500)),
    'Standard item partial refund test');
  if (select review_class from public.refund_requests where id=v_refund)<>'standard'
     or (select count(*) from public.refund_request_items
         where refund_request_id=v_refund and eligibility_class='standard'
           and delivery_type_snapshot='service')<>1 then
    raise exception 'Standard item eligibility snapshot was not persisted';
  end if;

  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_a,'amount_minor',2500)),
    'Exception item partial refund test');
  if (select review_class from public.refund_requests where id=v_refund)<>'exception_review'
     or (select count(*) from public.refund_request_items
         where refund_request_id=v_refund and eligibility_class='exception_review'
           and delivery_type_snapshot='service')<>1 then
    raise exception 'Exception item eligibility snapshot was not persisted';
  end if;

  if exists(select 1 from public.refund_request_items rri
    join public.order_items oi on oi.id=rri.order_item_id
    where rri.seller_id<>oi.seller_id
       or rri.delivery_type_snapshot<>oi.delivery_type_snapshot) then
    raise exception 'Refund allocation snapshots do not match immutable order item data';
  end if;
  select count(*)::integer,coalesce(sum(seller_net_reversal_minor),0)::bigint
    into v_seller_count,v_total
    from public.calculate_refund_item_seller_net_deltas(v_refund);
  if v_seller_count<>1 or v_total<>2500
     or (select count(*) from public.calculate_refund_item_seller_net_deltas(v_refund)
         where seller_net_reversal_minor<>2500)<>0 then
    raise exception 'Internal item-level Seller NET reversal calculator returned incorrect per-seller deltas';
  end if;

  -- A fractional proportional reversal rounds to the nearest whole paisa.
  -- The expected value is computed independently from the immutable item snapshot.
  alter table public.order_items disable trigger order_item_seller_net_snapshot_guard;
  update public.order_items set seller_net_minor=10000 where id=v_item_a;
  select line_total_minor into v_line_total from public.order_items where id=v_item_a;
  select round(10000::numeric*2500::numeric/v_line_total)::bigint
    into v_expected_reversal;
  if mod(10000::numeric*2500::numeric,v_line_total::numeric)=0 then
    raise exception 'Fractional rounding fixture unexpectedly became an exact minor-unit amount';
  end if;
  select seller_net_reversal_minor into v_total
    from public.calculate_refund_item_seller_net_deltas(v_refund);
  if v_total<>v_expected_reversal then
    raise exception 'Seller NET reversal did not round to the nearest whole paisa';
  end if;
  update public.order_items set seller_net_minor=10001 where id=v_item_a;
  alter table public.order_items enable trigger order_item_seller_net_snapshot_guard;

  -- Adversarially bypass the append-only trigger in this disposable test
  -- schema to prove the internal calculator independently rejects tampering.
  alter table public.refund_request_items disable trigger refund_request_items_immutable;
  update public.refund_request_items
     set delivery_type_snapshot='digital_file'
   where refund_request_id=v_refund;
  begin
    perform public.calculate_refund_item_seller_net_deltas(v_refund);
    raise exception 'Seller NET helper accepted a tampered delivery snapshot';
  exception when others then
    if sqlerrm='Seller NET helper accepted a tampered delivery snapshot' then raise; end if;
    if sqlerrm not like '%snapshot, or eligibility linkage is inconsistent%' then raise; end if;
  end;
  update public.refund_request_items
     set delivery_type_snapshot='service'
   where refund_request_id=v_refund;
  update public.refund_request_items
     set eligibility_class='standard'
   where refund_request_id=v_refund;
  begin
    perform public.calculate_refund_item_seller_net_deltas(v_refund);
    raise exception 'Seller NET helper accepted a tampered eligibility class';
  exception when others then
    if sqlerrm='Seller NET helper accepted a tampered eligibility class' then raise; end if;
    if sqlerrm not like '%snapshot, or eligibility linkage is inconsistent%' then raise; end if;
  end;
  update public.refund_request_items
     set eligibility_class='exception_review'
   where refund_request_id=v_refund;
  alter table public.refund_request_items enable trigger refund_request_items_immutable;

  -- Each seller's product requires its own refund request. The independent
  -- per-request Seller NET calculations must still preserve both seller balances.
  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_a,'amount_minor',1000)),
    'Seller A separate product refund');
  v_refund_b:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_b,'amount_minor',1000)),
    'Seller B separate product refund');
  select count(*)::integer,coalesce(sum(seller_net_reversal_minor),0)::bigint
    into v_seller_count,v_total
    from (
      select * from public.calculate_refund_item_seller_net_deltas(v_refund)
      union all
      select * from public.calculate_refund_item_seller_net_deltas(v_refund_b)
    ) per_request;
  if (select review_class from public.refund_requests where id=v_refund)<>'exception_review'
     or (select review_class from public.refund_requests where id=v_refund_b)<>'standard'
     or v_seller_count<>2 or v_total<>2000
     or (select count(*) from (
          select * from public.calculate_refund_item_seller_net_deltas(v_refund)
          union all
          select * from public.calculate_refund_item_seller_net_deltas(v_refund_b)
        ) per_request where seller_net_reversal_minor<>1000)<>0 then
    raise exception 'Separate product refund requests did not preserve each seller NET reversal';
  end if;

  -- A refund request without an immutable Seller NET snapshot must never
  -- produce a reversal amount. This fixture line was deliberately added after
  -- payment only to exercise the fail-closed helper path in disposable CI.
  v_refund_b:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_d,'amount_minor',100)),
    'Missing Seller NET snapshot must fail closed');
  begin
    perform public.calculate_refund_item_seller_net_deltas(v_refund_b);
    raise exception 'Seller NET helper accepted an item without an immutable snapshot';
  exception when others then
    if sqlerrm='Seller NET helper accepted an item without an immutable snapshot' then raise; end if;
    if sqlerrm not like '%Seller NET, delivery snapshot, or eligibility linkage is inconsistent%' then raise; end if;
  end;

  -- Each product is requested separately. The first reservation fits, but the
  -- second would exceed the captured payment's remaining balance.
  perform public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_c,'amount_minor',7501)),
    'First product within remaining captured balance');
  begin
    perform public.request_order_refund_items(v_payment,
      jsonb_build_array(jsonb_build_object('order_item_id',v_item_e,'amount_minor',7501)),
      'Second product exceeds remaining captured payment balance');
    raise exception 'Captured payment over-refund unexpectedly succeeded';
  exception when others then
    if sqlerrm='Captured payment over-refund unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%remaining captured payment balance%' then raise; end if;
  end;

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

  -- Cumulative rounding prevents repeated partial refunds from
  -- over- or under-reversing the immutable item Seller NET snapshot.
  alter table public.order_items disable trigger order_item_seller_net_snapshot_guard;
  update public.order_items set seller_net_minor=7000 where id=v_item_e;
  alter table public.order_items enable trigger order_item_seller_net_snapshot_guard;
  v_prior_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_e,'amount_minor',2500)),
    'Cumulative nearest-paisa first partial refund');
  select id into v_admin from public.profiles
   where role='admin' and is_active=true order by id limit 1;
  if v_prior_refund is null or v_admin is null then
    raise exception 'Cumulative rounding fixtures are incomplete';
  end if;
  update public.refund_requests
     set status='completed',
         review_reason='Cumulative rounding test approval',
         approved_by=v_admin,
         reviewed_at=now(),
         completed_by=v_admin,
         completed_at=now(),
         completion_reason='Cumulative rounding test completion',
         provider_reference='cum-'||v_prior_refund::text,
         proof_reference='test-proof-'||v_prior_refund::text
   where id=v_prior_refund;
  insert into public.refund_seller_adjustments(refund_request_id,seller_id,amount_minor)
  values(v_prior_refund,'11000000-0000-0000-0000-000000000001',
    round(7000::numeric*2500::numeric/7501::numeric)::bigint);

  v_next_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_e,'amount_minor',1000)),
    'Cumulative nearest-paisa rounding follow-up');
  select round(7000::numeric*3500::numeric/7501::numeric)::bigint
       - round(7000::numeric*2500::numeric/7501::numeric)::bigint
    into v_expected_reversal;
  select seller_net_reversal_minor into v_total
    from public.calculate_refund_item_seller_net_deltas(v_next_refund);
  if v_total<>v_expected_reversal or v_total<>933 then
    raise exception 'Repeated partial refunds did not reconcile to the cumulative nearest-paisa Seller NET target';
  end if;

  -- Keep this arithmetic-only fixture from consuming captured-payment
  -- reservations used by the independent concurrency test below.
  delete from public.refund_seller_adjustments where refund_request_id=v_prior_refund;
  update public.refund_requests
     set status='rejected',review_reason='Cumulative test fixture cleanup',
         approved_by=null,reviewed_at=now(),completed_by=null,completed_at=null,
         completion_reason=null,provider_reference=null,proof_reference=null
   where id in (v_prior_refund,v_next_refund);

  if has_function_privilege('anon',
       'public.request_order_refund(uuid,bigint,text)','execute')
     or has_function_privilege('authenticated',
       'public.request_order_refund(uuid,bigint,text)','execute') then
    raise exception 'Legacy amount-only refund API remains executable by browser roles';
  end if;
end $$;

select 'item-level refund request runtime checks passed' as result;
