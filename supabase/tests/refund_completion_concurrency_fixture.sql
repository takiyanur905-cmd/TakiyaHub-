\set ON_ERROR_STOP on
-- Disposable full-schema PostgreSQL fixture for concurrent refund completion.
-- Requires full_schema_payment_earning_runtime.sql and all refund drafts.
-- Two 6,000 refunds compete against one 10,000 payment; only one may complete.

insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values ('77000000-0000-0000-0000-000000000001',
        '21000000-0000-0000-0000-000000000001',
        'pending_payment','BDT',10000,0,10000);

insert into public.order_items(
 id,order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor
) values (
 '77500000-0000-0000-0000-000000000001',
 '77000000-0000-0000-0000-000000000001',
 '72000000-0000-0000-0000-000000000002',
 '11000000-0000-0000-0000-000000000002',
 'Concurrent refund item',10000,1,10000
);

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '77000000-0000-0000-0000-000000000001',
 'concurrency-fixture','CONCURRENT-REFUND-PAYMENT-001',10000,0,'BDT'
);
reset role;

insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select x.refund_id,'77000000-0000-0000-0000-000000000001',pr.id,
       '21000000-0000-0000-0000-000000000001','BDT',6000,'approved',
       'Concurrent cumulative refund cap test',x.idempotency_key,
       x.approver_id,now()
from public.payment_records pr
cross join (values
 ('78000000-0000-0000-0000-000000000001'::uuid,'concurrent-refund-key-01','22000000-0000-0000-0000-000000000001'::uuid),
 ('78000000-0000-0000-0000-000000000002'::uuid,'concurrent-refund-key-02','22000000-0000-0000-0000-000000000002'::uuid)
 ) as x(refund_id,idempotency_key,approver_id)
where pr.order_id='77000000-0000-0000-0000-000000000001'
  and pr.status='verified';

insert into public.refund_request_lines(
 refund_request_id,order_item_id,seller_id,gross_refund_minor
) values
 ('78000000-0000-0000-0000-000000000001','77500000-0000-0000-0000-000000000001',
  '11000000-0000-0000-0000-000000000002',6000),
 ('78000000-0000-0000-0000-000000000002','77500000-0000-0000-0000-000000000001',
  '11000000-0000-0000-0000-000000000002',6000);

insert into public.refund_events(
 refund_request_id,actor_id,event_type,from_status,to_status,note
) values
 ('78000000-0000-0000-0000-000000000001','22000000-0000-0000-0000-000000000001',
  'approved','requested','approved','Approved concurrent completion fixture'),
 ('78000000-0000-0000-0000-000000000002','22000000-0000-0000-0000-000000000002',
  'approved','requested','approved','Approved concurrent completion fixture');

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_mark_refund_processing(
 '78000000-0000-0000-0000-000000000001','Concurrent refund A fixture approved'
);
select public.admin_mark_refund_processing(
 '78000000-0000-0000-0000-000000000002','Concurrent refund B fixture approved'
);
reset role;

select 'concurrent refund completion fixture ready' as result;


-- Third approved refund isolates the cancellation-vs-processing state race.
insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select '78000000-0000-0000-0000-000000000003'::uuid,
       '77000000-0000-0000-0000-000000000001'::uuid,pr.id,
       '21000000-0000-0000-0000-000000000001','BDT',1000,'approved',
       'Concurrent cancellation versus processing test','concurrent-refund-key-03',
       '22000000-0000-0000-0000-000000000001',now()
from public.payment_records pr
where pr.order_id='77000000-0000-0000-0000-000000000001'
  and pr.status='verified'
limit 1;

insert into public.refund_request_lines(
 refund_request_id,order_item_id,seller_id,gross_refund_minor
) values (
 '78000000-0000-0000-0000-000000000003',
 '77500000-0000-0000-0000-000000000001',
 '11000000-0000-0000-0000-000000000002',1000
);

insert into public.refund_events(
 refund_request_id,actor_id,event_type,from_status,to_status,note
) values (
 '78000000-0000-0000-0000-000000000003',
 '22000000-0000-0000-0000-000000000001',
 'approved','requested','approved','Approved cancellation race fixture'
);
