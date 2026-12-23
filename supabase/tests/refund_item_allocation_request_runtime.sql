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
  id,order_id,product_id,seller_id,product_title_snapshot,
  unit_price_minor,quantity,line_total_minor,delivery_type_snapshot,seller_net_minor
) values
 (
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d11',
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10',
  '72000000-0000-0000-0000-000000000001',
  '11000000-0000-0000-0000-000000000001',
  'Seller A item refund fixture',10001,1,10001,'service',10001
 ),
 (
  '7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d12',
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
  v_refund_a uuid;
  v_refund_b uuid;
  v_refund_a2 uuid;
  v_refund_tx uuid;
  v_adjustment_total bigint;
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

  -- Extend the authenticated SECURITY DEFINER authorization matrix to the
  -- refund/lifecycle/service RPCs introduced after the original 14-RPC suite.
  begin
    perform public.admin_review_account_lifecycle_request(
      '99999999-9999-9999-9999-999999999999','reject','Customer must be denied'
    );
    raise exception 'Customer invoked Admin account lifecycle review';
  exception when others then
    if sqlerrm='Customer invoked Admin account lifecycle review' then raise; end if;
    if sqlerrm not like '%Admin permission required%' then raise; end if;
  end;
  begin
    perform public.admin_review_order_refund(
      '99999999-9999-9999-9999-999999999999','rejected','Customer must be denied'
    );
    raise exception 'Customer invoked Admin refund review';
  exception when others then
    if sqlerrm='Customer invoked Admin refund review' then raise; end if;
    if sqlerrm not like '%Active administrator permission required%' then raise; end if;
  end;
  begin
    perform public.seller_record_service_event(
      v_item_a,'started','Customer is not the assigned seller',null
    );
    raise exception 'Customer recorded another seller service event';
  exception when others then
    if sqlerrm='Customer recorded another seller service event' then raise; end if;
    if sqlerrm not like '%Only the assigned active seller or an admin%' then raise; end if;
  end;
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

  -- Maker-checker: Admin A approves; a different Admin B confirms the
  -- externally completed provider refund. The RPC posts only the item Seller NET
  -- reversal and a balanced journal; it never calls a payment provider.
  v_refund_a:=v_refund;
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);
  perform public.admin_review_order_refund(v_refund_a,'approved','Approve Seller A item refund');
  -- The approving Admin cannot complete the same request.
  begin
    perform public.admin_complete_order_refund(
      v_refund_a,'ITEM-REFUND-PROVIDER-A-0001','proof:item-refund-A-0001',
      'Same-admin completion must be rejected'
    );
    raise exception 'Approving administrator completed their own refund';
  exception when others then
    if sqlerrm='Approving administrator completed their own refund' then raise; end if;
    if sqlerrm not like '%different administrator%' then raise; end if;
  end;
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',true);
  perform public.admin_complete_order_refund(
    v_refund_a,'ITEM-REFUND-PROVIDER-A-0001','proof:item-refund-A-0001',
    'Provider confirmed Seller A item refund'
  );
  if (select status from public.refund_requests where id=v_refund_a)<>'completed'
     or (select sum(amount_minor) from public.refund_seller_adjustments
          where refund_request_id=v_refund_a)<>2500 then
    raise exception 'Seller A item refund completion or ledger attribution failed';
  end if;
  select id into v_refund_tx from public.ledger_transactions
   where reference_type='order_refund' and reference_id=v_refund_a;
  if v_refund_tx is null or not public.ledger_transaction_is_balanced(v_refund_tx) then
    raise exception 'Seller A item refund journal is missing or unbalanced';
  end if;

  -- Return to the customer identity before submitting the next request.
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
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

  v_refund_b:=v_refund;
  perform set_config('request.jwt.claim.role','authenticated',true);
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);
  perform public.admin_review_order_refund(v_refund_b,'approved','Approve Seller B item refund');
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',true);
  perform public.admin_complete_order_refund(
    v_refund_b,'ITEM-REFUND-PROVIDER-B-0001','proof:item-refund-B-0001',
    'Provider confirmed Seller B item refund'
  );
  if (select status from public.refund_requests where id=v_refund_b)<>'completed'
     or (select sum(amount_minor) from public.refund_seller_adjustments
          where refund_request_id=v_refund_b)<>2500 then
    raise exception 'Seller B item refund completion or ledger attribution failed';
  end if;
  select id into v_refund_tx from public.ledger_transactions
   where reference_type='order_refund' and reference_id=v_refund_b;
  if v_refund_tx is null or not public.ledger_transaction_is_balanced(v_refund_tx) then
    raise exception 'Seller B item refund journal is missing or unbalanced';
  end if;

  -- A second partial refund for the same product must reverse only the
  -- cumulative incremental Seller NET delta, without rounding drift.
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
  v_refund:=public.request_order_refund_items(v_payment,
    jsonb_build_array(jsonb_build_object('order_item_id',v_item_a,'amount_minor',1500)),
    'Additional partial refund for first product');
  v_refund_a2:=v_refund;
  select seller_id,seller_net_reversal_minor into v_delta_seller,v_delta_minor
    from public.calculate_refund_item_seller_net_deltas(v_refund_a2);
  if v_delta_seller is distinct from
       (select seller_id from public.order_items where id=v_item_a)
     or v_delta_minor<>1500 then
    raise exception 'Cumulative same-item Seller NET delta is incorrect: seller %, delta %',
      v_delta_seller,v_delta_minor;
  end if;
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);
  perform public.admin_review_order_refund(v_refund_a2,'approved','Approve additional first-item partial refund');
  perform set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',true);
  perform public.admin_complete_order_refund(
    v_refund_a2,'ITEM-REFUND-PROVIDER-A-0002','proof:item-refund-A-0002',
    'Provider confirmed additional first-item partial refund'
  );
  if (select status from public.refund_requests where id=v_refund_a2)<>'completed'
     or (select sum(amount_minor) from public.refund_seller_adjustments
          where refund_request_id=v_refund_a2)<>1500 then
    raise exception 'Additional same-item partial refund completion failed';
  end if;
  select id into v_refund_tx from public.ledger_transactions
   where reference_type='order_refund' and reference_id=v_refund_a2;
  if v_refund_tx is null or not public.ledger_transaction_is_balanced(v_refund_tx) then
    raise exception 'Additional same-item partial refund journal is missing or unbalanced';
  end if;

  -- Later over-allocation and duplicate-item attempts are customer actions.
  perform set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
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
  -- The settlement RPC has no direct API/service-role EXECUTE grant while
  -- the feature flag remains off. CI invokes it as the database owner above
  -- solely to exercise the complete item-level maker-checker/ledger draft.
  if has_function_privilege('anon',
       'public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('authenticated',
       'public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('service_role',
       'public.admin_complete_order_refund(uuid,text,text,text)','execute') then
    raise exception 'A client or service role can execute unreleased refund completion';
  end if;
  select coalesce(sum(amount_minor),0)::bigint into v_adjustment_total
    from public.refund_seller_adjustments
   where refund_request_id in (v_refund_a,v_refund_b,v_refund_a2);
  if v_adjustment_total<>6500
     or (select sum(amount_minor) from public.refund_seller_adjustments
          where seller_id='11000000-0000-0000-0000-000000000001'
            and refund_request_id in (v_refund_a,v_refund_b,v_refund_a2))<>4000
     or (select sum(amount_minor) from public.refund_seller_adjustments
          where seller_id='11000000-0000-0000-0000-000000000002'
            and refund_request_id in (v_refund_a,v_refund_b,v_refund_a2))<>2500 then
    raise exception 'Seller-specific refund adjustments do not match each refunded order item';
  end if;
  if (select status from public.payment_records where id=v_payment)<>'partially_refunded'
     or (select count(*) from public.ledger_transactions
          where reference_type='order_refund' and reference_id in (v_refund_a,v_refund_b,v_refund_a2))<>3 then
    raise exception 'Item-level partial refund payment state or journals are inconsistent';
  end if;

end $$;

select 'item-level refund request runtime checks passed' as result;
