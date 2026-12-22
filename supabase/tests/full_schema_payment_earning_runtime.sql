\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Exercises the trusted payment -> seller payable
-- recognition path before payout tests. No live provider or database is used.

insert into auth.users(id,raw_user_meta_data) values
 ('11000000-0000-0000-0000-000000000001','{"display_name":"Earning Seller A"}'),
 ('11000000-0000-0000-0000-000000000002','{"display_name":"Earning Seller B"}'),
 ('21000000-0000-0000-0000-000000000001','{"display_name":"Earning Customer"}'),
 ('22000000-0000-0000-0000-000000000001','{"display_name":"Finance Admin A"}'),
 ('22000000-0000-0000-0000-000000000002','{"display_name":"Finance Admin B"}');

update public.profiles set role='seller'::public.account_role
 where id in ('11000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000002');
update public.profiles set role='admin'::public.account_role
 where id in ('22000000-0000-0000-0000-000000000001','22000000-0000-0000-0000-000000000002');

insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
values
 ('72000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Seller A item','earning-seller-a','A test product summary','A test product description','test',10001,'BDT','service','published'),
 ('72000000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000002','Seller B item','earning-seller-b','B test product summary','B test product description','test',10000,'BDT','service','published'),
 ('72000000-0000-0000-0000-000000000003','11000000-0000-0000-0000-000000000001','Second order','earning-second-order','Second test product summary','Second test product description','test',5000,'BDT','service','published');

insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values
 ('71000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','pending_payment','BDT',20001,0,20001),
 ('71000000-0000-0000-0000-000000000002','21000000-0000-0000-0000-000000000001','pending_payment','BDT',5000,0,5000);

insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot
)
values
 ('71000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Seller A item',10001,1,10001,'service'),
 ('71000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000002','Seller B item',10000,1,10000,'service'),
 ('71000000-0000-0000-0000-000000000002','72000000-0000-0000-0000-000000000003','11000000-0000-0000-0000-000000000001','Second order',5000,1,5000,'service');

-- Browser roles must not execute the trusted payment posting RPC.
do $$ begin
 if has_function_privilege('anon','public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','execute')
    or has_function_privilege('authenticated','public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','execute') then
   raise exception 'browser role can execute trusted payment posting';
 end if;
end $$;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
create temporary table payment_post_result as
select public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000001',
 'test-provider','PAYMENT-EARNING-0001',20001,20001,'BDT'
) as payment_id;
grant select on payment_post_result to service_role;

-- Exact journal conservation and seller-level allocation are checked from ledger rows.
reset role;
do $$ declare v_tx uuid; v_a bigint; v_b bigint; v_commission bigint; v_retained bigint; v_debit bigint;
begin
 select id into v_tx from public.ledger_transactions
  where reference_type='order_payment' and reference_id='71000000-0000-0000-0000-000000000001';
 if v_tx is null then raise exception 'payment journal missing'; end if;
 select coalesce(sum(debit_minor),0) into v_debit from public.ledger_entries where transaction_id=v_tx;
 select coalesce(sum(credit_minor),0) into v_commission
 from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
 where e.transaction_id=v_tx and a.code='4000';
 select coalesce(sum(e.credit_minor-e.debit_minor),0) into v_retained
 from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
 where e.transaction_id=v_tx and a.code='2200';
 select coalesce(sum(e.credit_minor-e.debit_minor),0) into v_a
 from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
 where a.seller_id='11000000-0000-0000-0000-000000000001';
 select coalesce(sum(e.credit_minor-e.debit_minor),0) into v_b
 from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
 where a.seller_id='11000000-0000-0000-0000-000000000002';
 if v_debit<>20001 or v_commission<>0 or v_retained<>0 then raise exception 'Zero commission must create zero Marketplace income and zero retained residual'; end if;
 if v_a+v_b+v_commission+v_retained<>20001 then raise exception 'Seller NET plus zero income/residual does not equal captured amount'; end if;
 if v_a<>10001 or v_b<>10000 then raise exception 'Zero-rate Seller NET must equal each seller gross line total: %, %',v_a,v_b; end if;
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000001')<>'paid' then
   raise exception 'verified payment did not mark order paid';
 end if;
 if (select commission_minor from public.orders where id='71000000-0000-0000-0000-000000000001')<>20001 then
   raise exception 'commission snapshot missing from order';
 end if;

 -- Per-item Seller NET snapshots must equal each item line under the initial 0% policy.
 if exists (
   select 1 from public.order_items
    where order_id='71000000-0000-0000-0000-000000000001'
      and seller_net_minor is distinct from line_total_minor
 ) then
   raise exception 'paid order item Seller NET snapshot does not equal its line total';
 end if;
 if exists (
   select 1 from public.order_items
    where order_id='71000000-0000-0000-0000-000000000002'
      and seller_net_minor is not null
 ) then
   raise exception 'pending order unexpectedly has a Seller NET snapshot';
 end if;
 if (select seller_net_minor
       from public.order_items
      where order_id='94000000-0000-0000-0000-000000000001')<>1501 then
   raise exception 'migration did not backfill historical paid order item Seller NET snapshot';
 end if;
 if exists (
   with item_totals as (
     select seller_id,sum(seller_net_minor)::bigint as seller_net
       from public.order_items
      where order_id='71000000-0000-0000-0000-000000000001'
      group by seller_id
   )
   select 1
     from item_totals it
     left join public.ledger_accounts la
       on la.seller_id=it.seller_id and la.account_type='liability'
     left join public.ledger_entries le
       on le.account_id=la.id and le.transaction_id=v_tx
    group by it.seller_id,it.seller_net
   having coalesce(sum(le.credit_minor-le.debit_minor),0)<>it.seller_net
 ) then
   raise exception 'item Seller NET snapshots do not reconcile to seller ledger credits';
 end if;
end $$;

-- Exact retry returns the original payment ID and cannot duplicate the journal.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
do $$ declare v_retry uuid; v_original uuid;
begin
 select payment_id into v_original from payment_post_result;
 v_retry:=public.record_verified_order_payment(
  '71000000-0000-0000-0000-000000000001',
  'test-provider','PAYMENT-EARNING-0001',20001,20001,'BDT'
 );
 if v_retry is distinct from v_original then raise exception 'idempotent retry returned a different payment ID'; end if;
 if exists (
   select 1 from public.order_items
    where order_id='71000000-0000-0000-0000-000000000001'
      and seller_net_minor is distinct from line_total_minor
 ) then
   raise exception 'idempotent payment retry changed item Seller NET snapshots';
 end if;
end $$;

reset role;
-- A paid order's item Seller NET snapshots cannot be rewritten, even by service_role.
do $$ declare v_message text;
begin
 begin
  update public.order_items
     set seller_net_minor=seller_net_minor-1
   where order_id='71000000-0000-0000-0000-000000000001'
     and seller_net_minor>0;
  raise exception 'TEST FAILED: paid item Seller NET snapshot was mutable';
 exception when others then
  get stacked diagnostics v_message=message_text;
  if v_message <> 'Order item Seller NET snapshot is immutable' then
    raise exception 'TEST FAILED: unexpected snapshot immutability error: %',v_message;
  end if;
 end;
end $$;

-- Neither direct INSERT nor changing the gross line after snapshot may bypass the guard.
do $$ declare v_message text;
begin
 begin
  insert into public.order_items(
    order_id,product_id,seller_id,product_title_snapshot,
    unit_price_minor,quantity,line_total_minor,seller_net_minor
  ) values (
    '71000000-0000-0000-0000-000000000001',
    '72000000-0000-0000-0000-000000000001',
    '11000000-0000-0000-0000-000000000001',
    'Forged snapshot',1,1,1,1
  );
  raise exception 'TEST FAILED: direct insert supplied a Seller NET snapshot';
 exception when others then
  get stacked diagnostics v_message=message_text;
  if v_message <> 'Seller NET snapshots are written only by trusted payment posting' then
    raise exception 'TEST FAILED: unexpected direct snapshot insert error: %',v_message;
  end if;
 end;
 begin
  update public.order_items set line_total_minor=line_total_minor-1
   where order_id='71000000-0000-0000-0000-000000000001'
     and seller_net_minor>0;
  raise exception 'TEST FAILED: paid order item line value changed after snapshot';
 exception when others then
  get stacked diagnostics v_message=message_text;
  if v_message not in (
       'Order item Seller NET snapshot is immutable',
       'Order item purchase snapshots are immutable'
     ) then
    raise exception 'TEST FAILED: unexpected line-value immutability error: %',v_message;
  end if;
 end;
end $$;

set role service_role;
-- Same provider reference with different amount must fail closed.
do $$ begin
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000001',
   'test-provider','PAYMENT-EARNING-0001',19999,19999,'BDT'
  );
  raise exception 'mismatched retry unexpectedly accepted';
 exception when others then
  if sqlerrm='mismatched retry unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Payment retry details do not match the original verified record%' then raise; end if;
 end;
end $$;

-- At the approved initial 0% rate, Seller NET must equal the full captured amount.
do $$ begin
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000001',
   'test-provider','PAYMENT-EARNING-0001',20001,20000,'BDT'
  );
  raise exception 'non-zero commission unexpectedly accepted under initial zero-commission policy';
 exception when others then
  if sqlerrm='non-zero commission unexpectedly accepted under initial zero-commission policy' then raise; end if;
  if sqlerrm not like '%Initial zero-commission policy requires total Seller NET to equal captured amount%' then raise; end if;
 end;
end $$;

-- A provider reference already consumed by another order must roll back atomically.
do $$ begin
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000002',
   'test-provider','PAYMENT-EARNING-0001',5000,5000,'BDT'
  );
  raise exception 'duplicate provider reference unexpectedly accepted';
 exception when others then
  if sqlerrm='duplicate provider reference unexpectedly accepted' then raise; end if;
  if sqlstate<>'23505' then raise; end if;
 end;
end $$;
reset role;

do $$ begin
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000002')<>'pending_payment' then
   raise exception 'duplicate provider reference changed second order status';
 end if;
 if (select count(*) from public.payment_records where provider='test-provider' and provider_reference='PAYMENT-EARNING-0001')<>1 then
   raise exception 'duplicate provider reference created extra payment record';
 end if;
 if (select count(*) from public.ledger_transactions where reference_type='order_payment' and reference_id='71000000-0000-0000-0000-000000000001')<>1 then
   raise exception 'payment retry created duplicate journal';
 end if;
 if exists(select 1 from public.ledger_transactions where reference_type='order_payment' and reference_id='71000000-0000-0000-0000-000000000002') then
   raise exception 'failed duplicate reference left a partial journal';
 end if;
end $$;


-- Invalid provider details and amount/commission mismatches must leave no
-- payment row, ledger journal, or paid order behind.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
do $$ begin
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000002',
   'test-provider','PAYMENT-NONZERO-COMMISSION',5000,250,'BDT'
  );
  raise exception 'nonzero commission unexpectedly accepted under zero-commission policy';
 exception when others then
  if sqlerrm='nonzero commission unexpectedly accepted under zero-commission policy' then raise; end if;
  if sqlerrm not like '%Initial zero-commission policy requires total Seller NET to equal captured amount%' then raise; end if;
 end;
end $$;

do $$ begin
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000002',
   'test-provider','PAYMENT-WRONG-CURRENCY',5000,5000,'USD'
  );
  raise exception 'wrong currency unexpectedly accepted';
 exception when others then
  if sqlerrm='wrong currency unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Invalid verified payment or Seller NET details%' then raise; end if;
 end;
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000002',
   'test-provider','PAYMENT-WRONG-AMOUNT',4999,4999,'BDT'
  );
  raise exception 'wrong captured amount unexpectedly accepted';
 exception when others then
  if sqlerrm='wrong captured amount unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Verified amount, currency, or Seller NET does not match order%' then raise; end if;
 end;
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000002',
   'test-provider','PAYMENT-EXCESS-SELLER-NET',5000,5001,'BDT'
  );
  raise exception 'commission greater than captured amount unexpectedly accepted';
 exception when others then
  if sqlerrm='commission greater than captured amount unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%Invalid verified payment or Seller NET details%' then raise; end if;
 end;
end $$;
reset role;

-- Authenticated browser sessions cannot invoke the trusted posting function.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
do $$ begin
 begin
  perform public.record_verified_order_payment(
   '71000000-0000-0000-0000-000000000002',
   'test-provider','PAYMENT-BROWSER-ATTEMPT',5000,250,'BDT'
  );
  raise exception 'authenticated browser unexpectedly executed payment posting';
 exception when insufficient_privilege then
  null;
 end;
end $$;
reset role;

do $$ begin
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000002')<>'pending_payment' then
   raise exception 'rejected payment attempt changed order status';
 end if;
 if exists(select 1 from public.payment_records where order_id='71000000-0000-0000-0000-000000000002') then
   raise exception 'rejected payment attempt persisted a payment record';
 end if;
 if exists(select 1 from public.ledger_transactions where reference_id='71000000-0000-0000-0000-000000000002') then
   raise exception 'rejected payment attempt left a ledger journal';
 end if;
end $$;


-- Integrated earning -> seller request -> two-admin payout settlement.
-- This proves payout consumes the exact payable created by the verified sale.
create temporary table earning_to_payout_result(payout_id uuid);
grant select,insert on earning_to_payout_result to authenticated;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
insert into earning_to_payout_result
select public.request_seller_payout(5000,'integration test: payout from verified sale');
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout((select payout_id from earning_to_payout_result),'approve',null,null);
do $$ begin
 begin
  perform public.admin_review_seller_payout((select payout_id from earning_to_payout_result),'mark_paid',null,'EARNING-PAYOUT-REF-01');
  raise exception 'approving admin also settled seller earning payout';
 exception when others then
  if sqlerrm='approving admin also settled seller earning payout' then raise; end if;
  if sqlerrm not like '%different finance administrator%' then raise; end if;
 end;
end $$;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_review_seller_payout((select payout_id from earning_to_payout_result),'mark_paid',null,'EARNING-PAYOUT-REF-01');
reset role;

do $$ declare v_account uuid; v_balance bigint; v_tx uuid;
begin
 select id into v_account from public.ledger_accounts
  where seller_id='11000000-0000-0000-0000-000000000001' and account_type='liability' and is_active;
 select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
  from public.ledger_entries where account_id=v_account;
 if v_balance<>5001 then raise exception 'seller payable after 5000 payout should be 5001, got %',v_balance; end if;
 select id into v_tx from public.ledger_transactions
  where reference_type='seller_payout'
    and reference_id=(select payout_id from earning_to_payout_result);
 if v_tx is null or not public.ledger_transaction_is_balanced(v_tx) then
   raise exception 'integrated payout journal missing or unbalanced';
 end if;
 if (select status from public.seller_payout_requests where id=(select payout_id from earning_to_payout_result))<>'paid' then
   raise exception 'integrated payout did not reach paid status';
 end if;
 if (select approved_by from public.seller_payout_requests where id=(select payout_id from earning_to_payout_result))<>'22000000-0000-0000-0000-000000000001' then
   raise exception 'integrated payout approver attribution mismatch';
 end if;
 if (select paid_by from public.seller_payout_requests where id=(select payout_id from earning_to_payout_result))<>'22000000-0000-0000-0000-000000000002' then
   raise exception 'integrated payout payer attribution mismatch';
 end if;
end $$;

-- A payout request cannot exceed the seller's remaining accrued payable.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.request_seller_payout(5501,'must exceed remaining payable');
  raise exception 'payout above remaining seller payable unexpectedly accepted';
 exception when others then
  if sqlerrm='payout above remaining seller payable unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%exceeds available accrued payable%' then raise; end if;
 end;
end $$;
reset role;

select 'trusted payment earning-recognition runtime checks passed' as result;
