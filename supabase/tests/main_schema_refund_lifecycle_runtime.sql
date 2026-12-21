\set ON_ERROR_STOP on
-- Runs only after migrations 001–013, main_schema_refund_lifecycle draft,
-- and full_schema_payment_earning_runtime.sql in disposable PostgreSQL CI.
-- Reuses the two-seller paid order and synthetic Auth users from that test.

create temporary table refund_test_payment as
select id as payment_id
from public.payment_records
where order_id='71000000-0000-0000-0000-000000000001';
grant select on refund_test_payment to authenticated;

do $$ begin
 if (select count(*) from refund_test_payment)<>1 then
   raise exception 'refund test requires exactly one verified payment fixture';
 end if;
 if has_table_privilege('anon','public.refund_requests','select')
    or has_table_privilege('anon','public.refund_requests','insert')
    or has_table_privilege('authenticated','public.refund_requests','insert')
    or has_table_privilege('authenticated','public.refund_requests','update')
    or has_table_privilege('authenticated','public.refund_requests','delete') then
   raise exception 'refund request table grants are broader than read-only authenticated access';
 end if;
 if has_function_privilege('anon','public.request_order_refund(uuid,bigint,text)','execute')
    or has_function_privilege('anon','public.admin_review_order_refund(uuid,text,text)','execute')
    or has_function_privilege('anon','public.admin_complete_order_refund(uuid,text,text,text)','execute') then
   raise exception 'anon can execute a refund RPC';
 end if;
end $$;

-- Empty both seller payable balances using the existing two-admin payout process.
create temporary table refund_test_payouts(seller_id uuid primary key,payout_id uuid);
grant select,insert on refund_test_payouts to authenticated;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
insert into refund_test_payouts values(
 '11000000-0000-0000-0000-000000000001',
 public.request_seller_payout(5001,'drain payable before refund debt test')
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',false);
insert into refund_test_payouts values(
 '11000000-0000-0000-0000-000000000002',
 public.request_seller_payout(10000,'drain payable before refund debt test')
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout(payout_id,'approve',null,null)
from refund_test_payouts order by seller_id;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_review_seller_payout(payout_id,'mark_paid',null,
  case when seller_id='11000000-0000-0000-0000-000000000001'
       then 'REFUND-DEBT-DRAIN-A' else 'REFUND-DEBT-DRAIN-B' end)
from refund_test_payouts order by seller_id;
reset role;

do $$ begin
 if (select coalesce(sum(e.credit_minor-e.debit_minor),0)
       from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
      where a.seller_id='11000000-0000-0000-0000-000000000001')<>0
    or (select coalesce(sum(e.credit_minor-e.debit_minor),0)
       from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
      where a.seller_id='11000000-0000-0000-0000-000000000002')<>0 then
   raise exception 'seller payable balances were not drained before refund test';
 end if;
end $$;

create temporary table refund_test_ids(step integer primary key,refund_id uuid);
grant select,insert on refund_test_ids to authenticated;

-- The standard path rejects requests older than the inclusive seven-day window.
update public.orders set created_at=now()-interval '8 days'
 where id='71000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.request_order_refund(
   (select payment_id from refund_test_payment),100,'outside seven day window'
  );
  raise exception 'refund request outside seven days unexpectedly succeeded';
 exception when others then
  if sqlerrm='refund request outside seven days unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%within 7 days%' then raise; end if;
 end;
end $$;
reset role;
update public.orders set created_at=now()
 where id='71000000-0000-0000-0000-000000000001';

-- First partial refund: $40.00 (4000 paisa), reviewed by Admin A,
-- completed by Admin B. Admin A must not complete their own approval.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into refund_test_ids
select 1,public.request_order_refund(
 (select payment_id from refund_test_payment),4000,'first partial refund test'
);
reset role;

do $$ begin
 if (select review_class from public.refund_requests
      where id=(select refund_id from refund_test_ids where step=1))<>'standard' then
   raise exception 'undelivered service order was not classified as standard eligible';
 end if;
 if (select eligibility_checked_at from public.refund_requests
      where id=(select refund_id from refund_test_ids where step=1))
      > (select created_at+interval '168 hours' from public.orders
          where id='71000000-0000-0000-0000-000000000001') then
   raise exception 'standard refund eligibility timestamp exceeded seven-day window';
 end if;
end $$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select refund_id from refund_test_ids where step=1),'approved','reviewed first refund');
do $$ begin
 begin
  perform public.admin_complete_order_refund(
   (select refund_id from refund_test_ids where step=1),
   'REFUND-PROVIDER-0001','evidence:refund-0001','attempt by approving admin'
  );
  raise exception 'same admin completed own refund approval';
 exception when others then
  if sqlerrm='same admin completed own refund approval' then raise; end if;
  if sqlerrm not like '%different administrator%' then raise; end if;
 end;
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_complete_order_refund(
 (select refund_id from refund_test_ids where step=1),
 'REFUND-PROVIDER-0001','evidence:refund-0001','provider transfer confirmed'
);
reset role;

do $$ begin
 if (select status from public.refund_requests where id=(select refund_id from refund_test_ids where step=1))<>'completed' then
   raise exception 'first refund did not complete';
 end if;
 if (select amount_minor from public.refund_seller_adjustments
      where refund_request_id=(select refund_id from refund_test_ids where step=1)
        and seller_id='11000000-0000-0000-0000-000000000001')<>2000
    or (select amount_minor from public.refund_seller_adjustments
      where refund_request_id=(select refund_id from refund_test_ids where step=1)
        and seller_id='11000000-0000-0000-0000-000000000002')<>2000 then
   raise exception 'first multi-seller refund allocation did not use largest-remainder split';
 end if;
 if (select coalesce(sum(e.credit_minor-e.debit_minor),0)
       from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
      where a.seller_id='11000000-0000-0000-0000-000000000001')<>-2000
    or (select coalesce(sum(e.credit_minor-e.debit_minor),0)
       from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
      where a.seller_id='11000000-0000-0000-0000-000000000002')<>-2000 then
   raise exception 'refund after payout did not create seller debt';
 end if;
 if not public.ledger_transaction_is_balanced((
   select id from public.ledger_transactions
    where reference_type='order_refund'
      and reference_id=(select refund_id from refund_test_ids where step=1)
 )) then raise exception 'first refund journal is unbalanced'; end if;
end $$;

-- Future Seller NET earnings offset debt before another payout can be requested.
insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
values
 ('72000000-0000-0000-0000-000000000004','11000000-0000-0000-0000-000000000001','Debt recovery A','debt-recovery-a','A debt recovery product summary','A debt recovery product description','test',2000,'BDT','service','published'),
 ('72000000-0000-0000-0000-000000000005','11000000-0000-0000-0000-000000000002','Debt recovery B','debt-recovery-b','B debt recovery product summary','B debt recovery product description','test',2000,'BDT','service','published');
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('71000000-0000-0000-0000-000000000003','21000000-0000-0000-0000-000000000001','pending_payment','BDT',4000,0,4000);
insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot)
values
 ('71000000-0000-0000-0000-000000000003','72000000-0000-0000-0000-000000000004','11000000-0000-0000-0000-000000000001','Debt recovery A',2000,1,2000,'service'),
 ('71000000-0000-0000-0000-000000000003','72000000-0000-0000-0000-000000000005','11000000-0000-0000-0000-000000000002','Debt recovery B',2000,1,2000,'service');
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000003',
 'test-provider','PAYMENT-REFUND-DEBT-CLEAR-0001',4000,4000,'BDT'
);
reset role;

do $$ begin
 if (select coalesce(sum(e.credit_minor-e.debit_minor),0)
       from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
      where a.seller_id='11000000-0000-0000-0000-000000000001')<>0
    or (select coalesce(sum(e.credit_minor-e.debit_minor),0)
       from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id
      where a.seller_id='11000000-0000-0000-0000-000000000002')<>0 then
   raise exception 'future NET earnings did not fully offset prior seller debt';
 end if;
end $$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.request_seller_payout(1,'must not withdraw before debt is cleared and positive balance exists');
  raise exception 'payout unexpectedly accepted at zero Seller Payable';
 exception when others then
  if sqlerrm='payout unexpectedly accepted at zero Seller Payable' then raise; end if;
  if sqlerrm not like '%exceeds available accrued payable%' then raise; end if;
 end;
end $$;
reset role;

-- Second partial refund: cumulative total 10000; only incremental 3000 per seller.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into refund_test_ids
select 2,public.request_order_refund(
 (select payment_id from refund_test_payment),6000,'second partial refund test'
);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select refund_id from refund_test_ids where step=2),'approved','reviewed second refund');
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_complete_order_refund(
 (select refund_id from refund_test_ids where step=2),
 'REFUND-PROVIDER-0002','evidence:refund-0002','provider transfer confirmed'
);
reset role;

do $$ begin
 if (select sum(amount_minor) from public.refund_seller_adjustments
      where refund_request_id=(select refund_id from refund_test_ids where step=2))<>6000 then
   raise exception 'second refund did not post only the incremental 6000-paisa delta';
 end if;
 if (select sum(a.amount_minor) from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
      where r.payment_record_id=(select payment_id from refund_test_payment))<>10000 then
   raise exception 'cumulative Seller NET adjustments do not equal cumulative completed refunds';
 end if;
end $$;

-- Final partial refund completes the captured amount exactly; no rounding drift.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into refund_test_ids
select 3,public.request_order_refund(
 (select payment_id from refund_test_payment),10001,'final refund completion test'
);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select refund_id from refund_test_ids where step=3),'approved','reviewed final refund');
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_complete_order_refund(
 (select refund_id from refund_test_ids where step=3),
 'REFUND-PROVIDER-0003','evidence:refund-0003','provider transfer confirmed'
);
reset role;

do $$ begin
 if (select status from public.payment_records where id=(select payment_id from refund_test_payment))<>'refunded'
    or (select status from public.orders where id='71000000-0000-0000-0000-000000000001')<>'refunded' then
   raise exception 'full refund did not update payment/order state';
 end if;
 if (select sum(a.amount_minor) from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
      where r.payment_record_id=(select payment_id from refund_test_payment))<>20001 then
   raise exception 'final Seller NET reversals do not equal original captured gross';
 end if;
 if (select sum(a.amount_minor) from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
      where r.payment_record_id=(select payment_id from refund_test_payment)
        and a.seller_id='11000000-0000-0000-0000-000000000001')<>10001
    or (select sum(a.amount_minor) from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
      where r.payment_record_id=(select payment_id from refund_test_payment)
        and a.seller_id='11000000-0000-0000-0000-000000000002')<>10000 then
   raise exception 'final per-seller cumulative reversal differs from original Seller NET';
 end if;
 if (select count(*) from public.ledger_transactions
      where reference_type='order_refund'
        and reference_id in (select refund_id from refund_test_ids))<>3 then
   raise exception 'refund journals are missing or duplicated';
 end if;
 if exists(select 1 from public.ledger_transactions t
   where t.reference_type='order_refund'
     and t.reference_id in (select refund_id from refund_test_ids)
     and not public.ledger_transaction_is_balanced(t.id)) then
   raise exception 'one or more refund journals are unbalanced';
 end if;
end $$;

-- A different customer cannot read the first customer's refund record.
insert into auth.users(id,raw_user_meta_data)
values('21000000-0000-0000-0000-000000000003','{"display_name":"Other Customer"}');
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000003',false);
do $$ begin
 if (select count(*) from public.refund_requests)<>0 then
   raise exception 'cross-customer refund RLS isolation failed';
 end if;
end $$;
reset role;

-- Prepare a separate two-refund payment for a true concurrent completion race.
insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
values
 ('72000000-0000-0000-0000-000000000006','11000000-0000-0000-0000-000000000001','Race seller A','race-seller-a','Race seller A product summary','Race seller A product description','test',5000,'BDT','service','published'),
 ('72000000-0000-0000-0000-000000000007','11000000-0000-0000-0000-000000000002','Race seller B','race-seller-b','Race seller B product summary','Race seller B product description','test',5000,'BDT','service','published');
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('71000000-0000-0000-0000-000000000004','21000000-0000-0000-0000-000000000001','pending_payment','BDT',10000,0,10000);
insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot)
values
 ('71000000-0000-0000-0000-000000000004','72000000-0000-0000-0000-000000000006','11000000-0000-0000-0000-000000000001','Race seller A',5000,1,5000,'service'),
 ('71000000-0000-0000-0000-000000000004','72000000-0000-0000-0000-000000000007','11000000-0000-0000-0000-000000000002','Race seller B',5000,1,5000,'service');
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000004',
 'test-provider','PAYMENT-REFUND-RACE-0001',10000,10000,'BDT'
);
reset role;

create temporary table refund_race_payment as
select id as payment_id from public.payment_records
where order_id='71000000-0000-0000-0000-000000000004';
grant select on refund_race_payment to authenticated;
create temporary table refund_race_ids(step integer primary key,refund_id uuid);
grant select,insert on refund_race_ids to authenticated;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into refund_race_ids
select 1,public.request_order_refund(
 (select payment_id from refund_race_payment),
 3333,'concurrent refund A request'
);
insert into refund_race_ids
select 2,public.request_order_refund(
 (select payment_id from refund_race_payment),
 6667,'concurrent refund B request'
);
reset role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_order_refund((select refund_id from refund_race_ids where step=1),'approved','approve concurrent refund A');
select public.admin_review_order_refund((select refund_id from refund_race_ids where step=2),'approved','approve concurrent refund B');
reset role;

select 'main-schema refund lifecycle runtime checks passed' as result;
