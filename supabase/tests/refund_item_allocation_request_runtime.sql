\set ON_ERROR_STOP on
-- Disposable PostgreSQL runtime coverage for item-level refund request RPC.
-- Fixture order/payment is created by full_schema_payment_earning_runtime.sql.
do $$
declare
  v_payment uuid;
  v_item_a uuid;
  v_item_b uuid;
  v_refund uuid;
  v_refund_a uuid;
  v_refund_b uuid;
  v_tx uuid;
  v_seller_a uuid;
  v_seller_b uuid;
  v_amount bigint;
  v_payment_status text;
  v_payment_amount bigint;
  v_payload jsonb;
  v_total bigint;
  v_seller_count integer;
  v_delta_seller uuid;
  v_delta_minor bigint;
begin
  -- Isolated, deterministic order/payment fixture: earlier release-gate tests
  -- may fully refund the shared payment fixture, so this test owns its own row.
  insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
  values('71000000-0000-0000-0000-000000000100',
    '21000000-0000-0000-0000-000000000001','pending_payment','BDT',20001,0,20001);
  insert into public.order_items(
    order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,
    quantity,line_total_minor,delivery_type_snapshot,seller_net_minor
  ) values
   ('71000000-0000-0000-0000-000000000100','72000000-0000-0000-0000-000000000001',
    '11000000-0000-0000-0000-000000000001','Refund test seller A',10001,1,10001,'service',10001),
   ('71000000-0000-0000-0000-000000000100','72000000-0000-0000-0000-000000000002',
    '11000000-0000-0000-0000-000000000002','Refund test seller B',10000,1,10000,'service',10000);
  perform set_config('request.jwt.claim.role','service_role',true);
  perform public.record_verified_order_payment(
    '71000000-0000-0000-0000-000000000100',
    'test-provider','REFUND-ITEM-RUNTIME-0001',20001,20001,'BDT'
  );
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);

  select id into v_payment from public.payment_records
   where order_id='71000000-0000-0000-0000-000000000100';
  select id into v_item_a from public.order_items
   where order_id='71000000-0000-0000-0000-000000000100'
   order by id limit 1;
  select id into v_item_b from public.order_items
   where order_id='71000000-0000-0000-0000-000000000100'
   order by id offset 1 limit 1;
  if v_payment is null or v_item_a is null or v_item_b is null then
    raise exception 'Refund item allocation fixtures are incomplete';
  end if;
  select status,amount_minor into v_payment_status,v_payment_amount
    from public.payment_records where id=v_payment;
  raise notice 'Refund fixture payment before requests: status %, amount %',
    v_payment_status,v_payment_amount;
  if exists(select 1 from public.order_items
    where id in (v_item_a,v_item_b)
      and (seller_net_minor is null or seller_net_minor<>line_total_minor)) then
    raise exception 'Item Seller NET snapshots were not safely initialized under the zero-commission policy';
  end if;
  begin
    update public.order_items set seller_net_minor=seller_net_minor-1 where id=v_item_a;
    raise exception 'Mutable item Seller NET snapshot unexpectedly changed';
  exception when others then
    if sqlerrm='Mutable item Seller NET snapshot unexpectedly changed' then raise; end if;
    if sqlerrm not like '%purchase snapshots are immutable%' then raise; end if;
  end;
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
  v_refund_a:=v_refund;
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

  -- Admin A approves; the same administrator must not complete their own refund.
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);
  perform public.admin_review_order_refund(v_refund_a,'approved','Approve first seller item refund');
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);
  begin
    perform public.admin_complete_order_refund(v_refund_a,'provider-refund-a','https://proof.example/refund-a','Same admin must be rejected');
    raise exception 'Same finance administrator unexpectedly completed the refund';
  exception when others then
    if sqlerrm='Same finance administrator unexpectedly completed the refund' then raise; end if;
    if sqlerrm not like '%maker-checker%' then raise; end if;
  end;
  -- Admin B completes after separate external-refund evidence is supplied.
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',true);
  perform public.admin_complete_order_refund(v_refund_a,'provider-refund-a','https://proof.example/refund-a','External refund evidence checked by second admin');
  select status,amount_minor into v_payment_status,v_payment_amount from public.payment_records where id=v_payment;
  raise notice 'Refund fixture payment after first completion: status %, amount %',v_payment_status,v_payment_amount;

  select id into v_tx from public.ledger_transactions
   where reference_type='order_refund' and reference_id=v_refund_a;
  select seller_id into v_seller_a from public.order_items where id=v_item_a;
  if v_tx is null or not public.ledger_transaction_is_balanced(v_tx)
     or (select coalesce(sum(le.debit_minor),0) from public.ledger_entries le
         join public.ledger_accounts la on la.id=le.account_id
         where le.transaction_id=v_tx and la.seller_id=v_seller_a)<>2500
     or exists(select 1 from public.ledger_entries le
         join public.ledger_accounts la on la.id=le.account_id
         where le.transaction_id=v_tx and la.seller_id is not null and la.seller_id<>v_seller_a)
     or (select amount_minor from public.refund_seller_adjustments
         where refund_request_id=v_refund_a and seller_id=v_seller_a)<>2500 then
    raise exception 'First refund journal did not debit only Seller A by the item-level NET amount';
  end if;
  if (select status from public.refund_requests where id=v_refund_a)<>'completed'
     or (select status from public.payment_records where id=v_payment)<>'partially_refunded' then
    raise exception 'First item refund did not atomically update refund/payment state';
  end if;

  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_b,'amount_minor',2500)),
    'Second product partial refund');
  v_refund_b:=v_refund;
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

  -- Reverse the maker-checker direction for the second seller's product.
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',true);
  perform public.admin_review_order_refund(v_refund_b,'approved','Approve second seller item refund');
  perform set_config('role','none',true);
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);
  perform public.admin_complete_order_refund(v_refund_b,'provider-refund-b','https://proof.example/refund-b','External refund evidence checked by second admin');
  select status,amount_minor into v_payment_status,v_payment_amount from public.payment_records where id=v_payment;
  raise notice 'Refund fixture payment after second completion: status %, amount %',v_payment_status,v_payment_amount;

  select id into v_tx from public.ledger_transactions
   where reference_type='order_refund' and reference_id=v_refund_b;
  select seller_id into v_seller_b from public.order_items where id=v_item_b;
  if v_tx is null or not public.ledger_transaction_is_balanced(v_tx)
     or (select coalesce(sum(le.debit_minor),0) from public.ledger_entries le
         join public.ledger_accounts la on la.id=le.account_id
         where le.transaction_id=v_tx and la.seller_id=v_seller_b)<>2500
     or exists(select 1 from public.ledger_entries le
         join public.ledger_accounts la on la.id=le.account_id
         where le.transaction_id=v_tx and la.seller_id is not null and la.seller_id<>v_seller_b)
     or (select amount_minor from public.refund_seller_adjustments
         where refund_request_id=v_refund_b and seller_id=v_seller_b)<>2500 then
    raise exception 'Second refund journal did not debit only Seller B by the item-level NET amount';
  end if;
  if v_seller_a=v_seller_b then
    raise exception 'Seller regression fixture must represent two different sellers';
  end if;

  if exists(select 1 from public.refund_request_items rri
    join public.order_items oi on oi.id=rri.order_item_id
    where rri.seller_id<>oi.seller_id) then
    raise exception 'Seller snapshot does not match immutable order item seller';
  end if;

  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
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
end $$;

select 'item-level refund request runtime checks passed' as result;
