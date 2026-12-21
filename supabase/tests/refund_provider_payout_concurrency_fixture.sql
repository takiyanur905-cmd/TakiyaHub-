\set ON_ERROR_STOP on
-- Disposable full-schema fixture for provider-reference and refund/payout races.
-- Requires the payment earning fixture and all refund drafts.

insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values
 ('77000000-0000-0000-0000-000000000002','21000000-0000-0000-0000-000000000001','pending_payment','BDT',1000,0,1000),
 ('77000000-0000-0000-0000-000000000003','21000000-0000-0000-0000-000000000001','pending_payment','BDT',1000,0,1000),
 ('77000000-0000-0000-0000-000000000004','21000000-0000-0000-0000-000000000001','pending_payment','BDT',1000,0,1000);

insert into public.order_items(id,order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor)
values
 ('77500000-0000-0000-0000-000000000002','77000000-0000-0000-0000-000000000002','72000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Provider race A',1000,1,1000),
 ('77500000-0000-0000-0000-000000000003','77000000-0000-0000-0000-000000000003','72000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Provider race B',1000,1,1000),
 ('77500000-0000-0000-0000-000000000004','77000000-0000-0000-0000-000000000004','72000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Payout race refund',1000,1,1000);

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment('77000000-0000-0000-0000-000000000002','race-fixture','RACE-PAYMENT-002',1000,0,'BDT');
select public.record_verified_order_payment('77000000-0000-0000-0000-000000000003','race-fixture','RACE-PAYMENT-003',1000,0,'BDT');
select public.record_verified_order_payment('77000000-0000-0000-0000-000000000004','race-fixture','RACE-PAYMENT-004',1000,0,'BDT');
reset role;

insert into public.refund_requests(id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,customer_idempotency_key,reviewed_by,reviewed_at)
select x.refund_id,x.order_id,pr.id,'21000000-0000-0000-0000-000000000001','BDT',x.amount,'approved',
       'Concurrent provider and payout race fixture',x.key,'22000000-0000-0000-0000-000000000001',now()
from (values
 ('78000000-0000-0000-0000-000000000004'::uuid,'77000000-0000-0000-0000-000000000002'::uuid,500::bigint,'race-ref-key-04'),
 ('78000000-0000-0000-0000-000000000005'::uuid,'77000000-0000-0000-0000-000000000003'::uuid,500::bigint,'race-ref-key-05'),
 ('78000000-0000-0000-0000-000000000006'::uuid,'77000000-0000-0000-0000-000000000004'::uuid,500::bigint,'race-ref-key-06')
) x(refund_id,order_id,amount,key)
join public.payment_records pr on pr.order_id=x.order_id and pr.status='verified';

insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values
 ('78000000-0000-0000-0000-000000000004','77500000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000001',500),
 ('78000000-0000-0000-0000-000000000005','77500000-0000-0000-0000-000000000003','11000000-0000-0000-0000-000000000001',500),
 ('78000000-0000-0000-0000-000000000006','77500000-0000-0000-0000-000000000004','11000000-0000-0000-0000-000000000001',500);

insert into public.refund_events(refund_request_id,actor_id,event_type,from_status,to_status,note)
values
 ('78000000-0000-0000-0000-000000000004','22000000-0000-0000-0000-000000000001','approved','requested','approved','Fixture'),
 ('78000000-0000-0000-0000-000000000005','22000000-0000-0000-0000-000000000001','approved','requested','approved','Fixture'),
 ('78000000-0000-0000-0000-000000000006','22000000-0000-0000-0000-000000000001','approved','requested','approved','Fixture');

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_mark_refund_processing('78000000-0000-0000-0000-000000000004','Provider reference race fixture');
select public.admin_mark_refund_processing('78000000-0000-0000-0000-000000000005','Provider reference race fixture');
select public.admin_mark_refund_processing('78000000-0000-0000-0000-000000000006','Refund payout lock race fixture');
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
create temporary table payout_race_fixture(payout_id uuid);
grant select,insert on payout_race_fixture to authenticated;
insert into payout_race_fixture select public.request_seller_payout(7000,'Refund/payout lock race; exact pre-refund Seller Payable balance');
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout((select payout_id from payout_race_fixture),'approve',null,null);
reset role;

select 'provider-reference and refund-payout race fixture ready' as result;
