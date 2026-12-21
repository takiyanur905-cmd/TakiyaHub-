\set ON_ERROR_STOP on
-- Full-schema Main refund runtime. Run only after payment earning-recognition fixture.
-- Uses the paid multi-seller order 7100...001 from full_schema_payment_earning_runtime.sql.

-- Exercise real product-file entitlement, not only static function text.
-- The two digital products share one paid order; a settled refund must revoke
-- only the refunded order item, while a requested/approved refund keeps access.
update public.products
   set delivery_type='digital_file'
 where id in (
   '72000000-0000-0000-0000-000000000001',
   '72000000-0000-0000-0000-000000000002'
 );
insert into public.product_files(
  product_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values
 ('72000000-0000-0000-0000-000000000001',
  '72000000-0000-0000-0000-000000000001/refund-entitlement-a.pdf',
  'entitlement-a.pdf','application/pdf',128,
  '11000000-0000-0000-0000-000000000001'),
 ('72000000-0000-0000-0000-000000000002',
  '72000000-0000-0000-0000-000000000002/refund-entitlement-b.pdf',
  'entitlement-b.pdf','application/pdf',128,
  '11000000-0000-0000-0000-000000000002');

create temporary table refund_test_ids(first_id uuid,second_id uuid,final_id uuid,fourth_id uuid,payout_a uuid,payout_b uuid);
insert into refund_test_ids default values;
grant select,insert,update on refund_test_ids to authenticated,service_role;

-- Simulate a seller withdrawing most accrued earnings before a later refund.
-- The later refund is allowed to create a negative seller payable (seller debt).
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
update refund_test_ids set payout_a=
 public.request_seller_payout(4000,'withdraw before refund debt recovery test');
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout((select payout_a from refund_test_ids),'approve',null,null);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_review_seller_payout((select payout_a from refund_test_ids),'mark_paid',null,'PRE-REFUND-PAYOUT-0001');
reset role;

-- Buyer may request only their own refund; direct table writes stay denied.
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',false);
update refund_test_ids set payout_b=
 public.request_seller_payout(9000,'second seller payout before refund debt test');
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout((select payout_b from refund_test_ids),'approve',null,null);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_review_seller_payout((select payout_b from refund_test_ids),'mark_paid',null,'PRE-REFUND-PAYOUT-0002');
reset role;

-- The refund window is inclusive at seven calendar days in Asia/Dhaka.
update public.orders set created_at=now()-interval '7 days'
 where id='71000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ declare v_id uuid;
begin
 v_id:=public.request_order_refund(
  '71000000-0000-0000-0000-000000000001',
  (select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001'
    and product_id='72000000-0000-0000-0000-000000000001'),
  1,'Inclusive seven-day deadline boundary'
 );
 if not public.cancel_order_refund_request(v_id) then
  raise exception 'seven-day boundary request could not be cancelled';
 end if;
end $$;
reset role;
update public.orders set created_at=now()-interval '7 days'-interval '1 second'
 where id='71000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.request_order_refund(
   '71000000-0000-0000-0000-000000000001',
   (select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001'
     and product_id='72000000-0000-0000-0000-000000000001'),
   1,'Expired seven-day deadline test'
  );
  raise exception 'refund request after seven-day deadline unexpectedly accepted';
 exception when others then
  if sqlerrm='refund request after seven-day deadline unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Refund request deadline has passed%' then raise; end if;
 end;
end $$;
reset role;
update public.orders set created_at=now()
 where id='71000000-0000-0000-0000-000000000001';

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
update refund_test_ids set first_id=public.request_order_refund(
 '71000000-0000-0000-0000-000000000001', (select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001' and product_id='72000000-0000-0000-0000-000000000001'),
 2000,'First partial refund test'
);
do $$ begin
 if has_table_privilege('authenticated','public.refund_requests','INSERT')
    or has_table_privilege('authenticated','public.refund_requests','UPDATE')
    or has_table_privilege('authenticated','public.refund_allocations','SELECT')
    or has_table_privilege('anon','public.refund_requests','SELECT') then
   raise exception 'refund table grants are too broad';
 end if;
end $$;
reset role;

-- Requester cannot approve; distinct admin A approves.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.admin_review_order_refund((select first_id from refund_test_ids),'approve',null);
  raise exception 'refund requester approved own refund';
 exception when others then
  if sqlerrm='refund requester approved own refund' then raise; end if;
  if sqlerrm not like '%Admin permission required%' then raise; end if;
 end;
end $$;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.admin_review_order_refund((select first_id from refund_test_ids),null,'must not silently reject');
  raise exception 'NULL refund decision unexpectedly accepted';
 exception when others then
  if sqlerrm='NULL refund decision unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Unsupported refund decision%' then raise; end if;
 end;
 if (select status from public.refund_requests where id=(select first_id from refund_test_ids))<>'requested' then
  raise exception 'invalid NULL decision changed refund status';
 end if;
end $$;
select public.admin_review_order_refund((select first_id from refund_test_ids),'approve',null);
-- Approval is not settlement: both product downloads must remain available.
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 if (select count(*) from public.get_entitled_product_file('72000000-0000-0000-0000-000000000001'))<>1
    or (select count(*) from public.get_entitled_product_file('72000000-0000-0000-0000-000000000002'))<>1 then
   raise exception 'refund request/approval revoked digital access before settlement';
 end if;
 if not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000001')
    or not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000002') then
   raise exception 'Storage entitlement was revoked before refund settlement';
 end if;
end $$;
reset role;

-- Browser cannot call provider-confirmation RPC. A distinct admin first
-- records confirmation through their authenticated session; service_role cannot
-- spoof the confirmer UUID on its own.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.confirm_order_refund_settlement((select first_id from refund_test_ids));
reset role;
do $$ begin
 if has_function_privilege('anon','public.record_verified_order_refund(uuid,text,text,uuid)','execute')
    or has_function_privilege('authenticated','public.record_verified_order_refund(uuid,text,text,uuid)','execute')
    or not has_function_privilege('authenticated','public.confirm_order_refund_settlement(uuid)','execute') then
   raise exception 'browser role can execute trusted refund settlement';
 end if;
end $$;
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_refund(
 (select first_id from refund_test_ids),'test-provider','REFUND-REF-0001',
 '22000000-0000-0000-0000-000000000002'
);
-- Exact retry returns the same refund and posts no second journal.
select public.record_verified_order_refund(
 (select first_id from refund_test_ids),'test-provider','REFUND-REF-0001',
 '22000000-0000-0000-0000-000000000002'
);
reset role;

-- After provider-confirmed settlement, only the refunded order item loses access.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform * from public.get_entitled_product_file('72000000-0000-0000-0000-000000000001');
  raise exception 'settled refunded product still has a download entitlement';
 exception when others then
  if sqlerrm='settled refunded product still has a download entitlement' then raise; end if;
  if sqlerrm not like '%No current product-level paid entitlement%' then raise; end if;
 end;
 if public.can_read_digital_product_file('72000000-0000-0000-0000-000000000001') then
   raise exception 'Storage helper still grants the settled refunded product';
 end if;
 if (select count(*) from public.get_entitled_product_file('72000000-0000-0000-0000-000000000002'))<>1
    or not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000002') then
   raise exception 'non-refunded product lost download access after a partial refund';
 end if;
end $$;
reset role;

do $$ declare v_alloc bigint; v_tx uuid; v_count integer;
begin
 select sum(amount_minor)::bigint into v_alloc from public.refund_allocations
  where refund_id=(select first_id from refund_test_ids);
 if v_alloc<>2000 then raise exception 'first refund allocations do not equal 2000: %',v_alloc; end if;
 select id into v_tx from public.ledger_transactions
  where reference_type='order_refund' and reference_id=(select first_id from refund_test_ids);
 if v_tx is null or not public.ledger_transaction_is_balanced(v_tx) then
  raise exception 'first refund journal missing or unbalanced';
 end if;
 select count(*) into v_count from public.ledger_transactions
  where reference_type='order_refund' and reference_id=(select first_id from refund_test_ids);
 if v_count<>1 then raise exception 'idempotent retry created duplicate refund journals'; end if;
 if (select status from public.payment_records where order_id='71000000-0000-0000-0000-000000000001')<>'partially_refunded' then
  raise exception 'partial refund did not update payment status';
 end if;
end $$;

-- A second partial refund posts only the incremental cumulative allocation.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
update refund_test_ids set second_id=public.request_order_refund(
 '71000000-0000-0000-0000-000000000001', (select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001' and product_id='72000000-0000-0000-0000-000000000001'),
 3000,'Second partial refund test'
);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select second_id from refund_test_ids),'approve',null);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.confirm_order_refund_settlement((select second_id from refund_test_ids));
reset role;
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_refund(
 (select second_id from refund_test_ids),'test-provider','REFUND-REF-0002',
 '22000000-0000-0000-0000-000000000002'
);
reset role;

do $$ declare v_sum bigint; v_tx uuid; v_journals integer;
begin
 select sum(amount_minor)::bigint into v_sum from public.refund_allocations ra
 join public.refund_requests rr on rr.id=ra.refund_id
 where rr.payment_id=(select payment_id from public.refund_requests where id=(select first_id from refund_test_ids));
 if v_sum<>5000 then raise exception 'cumulative refund allocations should equal 5000, got %',v_sum; end if;
 select count(*) into v_journals from public.ledger_transactions
  where reference_type='order_refund'
    and reference_id in (select first_id from refund_test_ids union all select second_id from refund_test_ids);
 if v_journals<>2 then raise exception 'expected exactly two refund journals, got %',v_journals; end if;
 for v_tx in select id from public.ledger_transactions
   where reference_type='order_refund'
     and reference_id in (select first_id from refund_test_ids union all select second_id from refund_test_ids)
 loop
  if not public.ledger_transaction_is_balanced(v_tx) then raise exception 'refund journal % is unbalanced',v_tx; end if;
 end loop;
end $$;

-- Refund-after-payout debt policy: a refund debits the seller liability even
-- below zero; future verified sale credits naturally offset that negative payable.
-- This is a focused ledger invariant: negative Seller Payable is permitted and visible.
do $$ declare v_seller_account uuid; v_before bigint; v_after bigint;
begin
 select id into v_seller_account from public.ledger_accounts
  where seller_id='11000000-0000-0000-0000-000000000001' and account_type='liability';
 select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_before
  from public.ledger_entries where account_id=v_seller_account;
 if v_before<0 then
  -- No extra write: assert the account remains a liability and the negative balance
  -- is not silently converted into marketplace revenue.
  if (select account_type from public.ledger_accounts where id=v_seller_account)<>'liability' then
   raise exception 'seller debt is not represented by seller payable liability';
  end if;
 end if;
end $$;

-- Refund the second product through its own independent request.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
update refund_test_ids set fourth_id=public.request_order_refund(
 '71000000-0000-0000-0000-000000000001', (select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001' and product_id='72000000-0000-0000-0000-000000000002'),
 10000,'Separate seller B product refund'
);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select fourth_id from refund_test_ids),'approve',null);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.confirm_order_refund_settlement((select fourth_id from refund_test_ids));
reset role;
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_refund(
 (select fourth_id from refund_test_ids),'test-provider','REFUND-REF-0004',
 '22000000-0000-0000-0000-000000000002'
);
reset role;

-- Settle the remaining balance as a final full refund and verify the cap.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
update refund_test_ids set final_id=public.request_order_refund(
 '71000000-0000-0000-0000-000000000001', (select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001' and product_id='72000000-0000-0000-0000-000000000001'),
 5001,'Final partial refund for seller A item'
);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select final_id from refund_test_ids),'approve',null);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.confirm_order_refund_settlement((select final_id from refund_test_ids));
reset role;
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_refund(
 (select final_id from refund_test_ids),'test-provider','REFUND-REF-0003',
 '22000000-0000-0000-0000-000000000002'
);
reset role;

do $$ declare v_sum bigint; v_balance bigint; v_account uuid;
begin
 select sum(ra.amount_minor)::bigint into v_sum from public.refund_allocations ra
 join public.refund_requests rr on rr.id=ra.refund_id
 where rr.order_id='71000000-0000-0000-0000-000000000001';
 if v_sum<>20001 then raise exception 'full cumulative refund allocations should equal 20001, got %',v_sum; end if;
 if (select status from public.payment_records where order_id='71000000-0000-0000-0000-000000000001')<>'refunded' then
  raise exception 'fully refunded payment status was not recorded';
 end if;
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000001')<>'refunded' then
  raise exception 'fully refunded order status was not recorded';
 end if;
 if not exists(select 1 from public.order_status_events
   where order_id='71000000-0000-0000-0000-000000000001' and new_status='refunded') then
  raise exception 'full refund did not create an order status audit event';
 end if;
 select id into v_account from public.ledger_accounts
  where seller_id='11000000-0000-0000-0000-000000000001' and account_type='liability';
 select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
  from public.ledger_entries where account_id=v_account;
 if v_balance>=0 then raise exception 'refund after payout should create seller payable debt, got %',v_balance; end if;
 select id into v_account from public.ledger_accounts
  where seller_id='11000000-0000-0000-0000-000000000002' and account_type='liability';
 select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
  from public.ledger_entries where account_id=v_account;
 if v_balance>=0 then raise exception 'second seller refund after payout should create payable debt, got %',v_balance; end if;
end $$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.request_order_refund(
   '71000000-0000-0000-0000-000000000001',(select id from public.order_items where order_id='71000000-0000-0000-0000-000000000001' and product_id='72000000-0000-0000-0000-000000000001'),1,'Must fail after full refund'
  );
  raise exception 'refund above exhausted balance unexpectedly accepted';
 exception when others then
  if sqlerrm='refund above exhausted balance unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Only paid orders may be refunded%' then
   if sqlerrm not like '%verified BDT payment%' then raise; end if;
  end if;
 end;
end $$;
reset role;

select 'Main-schema refund lifecycle runtime checks passed' as result;
