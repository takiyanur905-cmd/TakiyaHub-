\set ON_ERROR_STOP on
-- Disposable PostgreSQL integration test only.
-- Run after:
--   * full_schema_payment_earning_runtime.sql
--   * refund schema + request/admin + processing/completion + failure/cancellation drafts
--   * line-aware digital entitlement + deliverables Storage boundary drafts
-- No hosted Supabase project or live payment provider is used.

-- Two digital products from different sellers, with product A deliberately
-- appearing on two separate order lines to prove line-level refund isolation.
insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values
 ('73000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001',
  'Digital A','digital-a-runtime','A digital product summary','A description','test',3000,'BDT','digital_file','published'),
 ('73000000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000002',
  'Digital B','digital-b-runtime','B digital product summary','B description','test',4000,'BDT','digital_file','published');

insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values ('74000000-0000-0000-0000-000000000001',
        '21000000-0000-0000-0000-000000000001',
        'pending_payment','BDT',9000,0,9000);

insert into public.order_items(
 id,order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor
) values
 ('75000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000001',
  '73000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Digital A line 1',3000,1,3000),
 ('75000000-0000-0000-0000-000000000002','74000000-0000-0000-0000-000000000001',
  '73000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Digital A line 2',2000,1,2000),
 ('75000000-0000-0000-0000-000000000003','74000000-0000-0000-0000-000000000001',
  '73000000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000002','Digital B line',4000,1,4000);

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '74000000-0000-0000-0000-000000000001',
 'digital-entitlement-test','DIGITAL-ENTITLEMENT-PAYMENT-01',9000,900,'BDT'
);
reset role;

-- Private Storage object and metadata both use the canonical deliverables path.
insert into storage.objects(bucket_id,name)
values
 ('takiya-product-files','73000000-0000-0000-0000-000000000001/deliverables/a-runtime.pdf'),
 ('takiya-product-files','73000000-0000-0000-0000-000000000002/deliverables/b-runtime.pdf');

insert into public.product_files(
 product_id,bucket_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values
 ('73000000-0000-0000-0000-000000000001','takiya-product-files',
  '73000000-0000-0000-0000-000000000001/deliverables/a-runtime.pdf','a-runtime.pdf','application/pdf',100,
  '11000000-0000-0000-0000-000000000001'),
 ('73000000-0000-0000-0000-000000000002','takiya-product-files',
  '73000000-0000-0000-0000-000000000002/deliverables/b-runtime.pdf','b-runtime.pdf','application/pdf',100,
  '11000000-0000-0000-0000-000000000002');

-- Initial paid access for both products.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001')
    or not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000002') then
   raise exception 'paid customer should initially access both digital products';
 end if;
 if (select count(*) from public.get_entitled_product_file('73000000-0000-0000-0000-000000000001')) <> 1
    or (select count(*) from public.get_entitled_product_file('73000000-0000-0000-0000-000000000002')) <> 1 then
   raise exception 'download RPC should return exactly one deliverable for each purchased product';
 end if;
end $$;
reset role;

-- Customer request/idempotency/cancellation, admin review/cancellation,
-- and provider-failure lifecycle are exercised before the accounting entitlement cases.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
declare v_id uuid; v_retry uuid;
begin
 v_id := public.request_order_refund(
  '74000000-0000-0000-0000-000000000001',
  jsonb_build_array(jsonb_build_object(
   'order_item_id','75000000-0000-0000-0000-000000000001',
   'gross_refund_minor',1000
  )),
  'Customer test cancellation request',
  'digital-refund-request-01'
 );
 v_retry := public.request_order_refund(
  '74000000-0000-0000-0000-000000000001',
  jsonb_build_array(jsonb_build_object(
   'order_item_id','75000000-0000-0000-0000-000000000001',
   'gross_refund_minor',1000
  )),
  'Customer test cancellation request',
  'digital-refund-request-01'
 );
 if v_retry <> v_id then raise exception 'exact refund request retry did not return original id'; end if;
 begin
  perform public.request_order_refund(
   '74000000-0000-0000-0000-000000000001',
   jsonb_build_array(jsonb_build_object(
    'order_item_id','75000000-0000-0000-0000-000000000001',
    'gross_refund_minor',1200
   )),
   'Customer test cancellation request',
   'digital-refund-request-01'
  );
  raise exception 'changed refund payload reused an idempotency key';
 exception when others then
  if sqlerrm not like '%Idempotency key was already used for a different refund request%' then raise; end if;
 end;
 perform public.customer_cancel_refund_request(v_id,'Customer withdrew request before review');
 if (select status from public.refund_requests where id=v_id) <> 'cancelled'
    or not exists(select 1 from public.refund_events where refund_request_id=v_id and event_type='cancelled') then
  raise exception 'customer cancellation did not persist state and event';
 end if;
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 perform public.request_order_refund(
  '74000000-0000-0000-0000-000000000001',
  jsonb_build_array(jsonb_build_object(
   'order_item_id','75000000-0000-0000-0000-000000000001',
   'gross_refund_minor',1000
  )),
  'Admin cancellation lifecycle test',
  'digital-refund-request-02'
 );
 perform public.request_order_refund(
  '74000000-0000-0000-0000-000000000001',
  jsonb_build_array(jsonb_build_object(
   'order_item_id','75000000-0000-0000-0000-000000000001',
   'gross_refund_minor',1000
  )),
  'Provider failure lifecycle test',
  'digital-refund-request-03'
 );
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$
declare v_id uuid;
begin
 select id into v_id from public.refund_requests
  where customer_id='21000000-0000-0000-0000-000000000001'
    and customer_idempotency_key='digital-refund-request-02';
 perform public.admin_review_refund_request(v_id,'approve','Reviewed and approved');
 perform public.admin_cancel_refund_request(v_id,'Confirmed provider settlement has not started');
 if (select status from public.refund_requests where id=v_id) <> 'cancelled' then
  raise exception 'admin cancellation did not release approved request';
 end if;

 select id into v_id from public.refund_requests
  where customer_id='21000000-0000-0000-0000-000000000001'
    and customer_idempotency_key='digital-refund-request-03';
 perform public.admin_review_refund_request(v_id,'approve','Approved for provider processing');
 perform public.admin_mark_refund_processing(v_id,'Provider attempt started in test');
 perform public.admin_mark_refund_failed(v_id,'Provider declined test settlement');
 if (select status from public.refund_requests where id=v_id) <> 'failed'
    or not exists(select 1 from public.refund_events where refund_request_id=v_id and event_type='failed') then
  raise exception 'provider failure transition or event was not persisted';
 end if;
 if (select status from public.payment_records where order_id='74000000-0000-0000-0000-000000000001') <> 'verified' then
  raise exception 'failed refund unexpectedly changed payment status';
 end if;
 if exists(select 1 from public.ledger_transactions where reference_type='customer_refund') then
  raise exception 'failed/cancelled refund unexpectedly posted a ledger journal';
 end if;
end $$;
reset role;

-- Refund 1: partial amount against A's first line. Approved/processing states
-- must not revoke access; completed partial amount must not revoke the line.
insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select '76000000-0000-0000-0000-000000000001',o.id,pr.id,o.customer_id,'BDT',1000,
 'approved','Partial digital line refund','digital-refund-test-01',
 '22000000-0000-0000-0000-000000000001',now()
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001'
  and pr.status='verified';

insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000001',
        '11000000-0000-0000-0000-000000000001',1000);
insert into public.refund_events(refund_request_id,actor_id,event_type,from_status,to_status,note)
values ('76000000-0000-0000-0000-000000000001','22000000-0000-0000-0000-000000000001',
        'approved','requested','approved','Approved isolated partial refund');

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001') then
   raise exception 'approved refund must not revoke digital access';
 end if;
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_mark_refund_processing('76000000-0000-0000-0000-000000000001','Provider processing test');
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001') then
   raise exception 'processing refund must not revoke digital access';
 end if;
end $$;
reset role;
-- The approving administrator cannot settle the same refund.
set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$
begin
 begin
  perform public.admin_complete_refund_request('76000000-0000-0000-0000-000000000001','SAME-ADMIN-REF-001','Must be blocked by maker-checker');
  raise exception 'same administrator completed an approved refund';
 exception when others then
  if sqlerrm not like '%A different administrator must complete refund settlement%' then raise; end if;
 end;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_complete_refund_request(
 '76000000-0000-0000-0000-000000000001','DIGITAL-REFUND-001','Confirmed partial refund of 1000'
);
-- Exact replay is idempotent: same provider reference + proof cannot create
-- a second journal. Changed settlement evidence must fail closed.
do $$
declare v_before integer; v_after integer;
begin
 select count(*) into v_before from public.ledger_transactions
  where reference_type='customer_refund'
    and reference_id='76000000-0000-0000-0000-000000000001';
 perform public.admin_complete_refund_request(
  '76000000-0000-0000-0000-000000000001','DIGITAL-REFUND-001','Confirmed partial refund of 1000'
 );
 select count(*) into v_after from public.ledger_transactions
  where reference_type='customer_refund'
    and reference_id='76000000-0000-0000-0000-000000000001';
 if v_before<>1 or v_after<>v_before then
   raise exception 'exact refund completion replay duplicated or lost the ledger journal';
 end if;
 begin
   perform public.admin_complete_refund_request(
    '76000000-0000-0000-0000-000000000001','DIGITAL-REFUND-CHANGED','Changed proof should be rejected'
   );
   raise exception 'completed refund accepted changed settlement evidence';
 exception when others then
   if sqlerrm='completed refund accepted changed settlement evidence' then raise; end if;
   if sqlerrm not like '%already completed with different provider details%' then raise; end if;
 end;
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001') then
   raise exception 'completed partial refund below line total must retain access';
 end if;
 if (select count(*) from public.get_entitled_product_file('73000000-0000-0000-0000-000000000001')) <> 1 then
   raise exception 'download RPC lost access after partial line refund';
 end if;
end $$;
reset role;

-- Refund 2: refund the remaining 2000 of A's first line. The cumulative
-- refund now fully refunds line 1, but A line 2 must preserve product A access.
insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select '76000000-0000-0000-0000-000000000002',o.id,pr.id,o.customer_id,'BDT',2000,
 'approved','Complete first digital line refund','digital-refund-test-02',
 '22000000-0000-0000-0000-000000000001',now()
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001'
  and pr.status='partially_refunded';

insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000002','75000000-0000-0000-0000-000000000001',
        '11000000-0000-0000-0000-000000000001',2000);
insert into public.refund_events(refund_request_id,actor_id,event_type,from_status,to_status,note)
values ('76000000-0000-0000-0000-000000000002','22000000-0000-0000-0000-000000000001',
        'approved','requested','approved','Approved completion of first line refund');

set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_mark_refund_processing('76000000-0000-0000-0000-000000000002','Second provider processing test');
select public.admin_complete_refund_request(
 '76000000-0000-0000-0000-000000000002','DIGITAL-REFUND-002','Confirmed remaining first-line refund'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001') then
   raise exception 'second purchased order_item should preserve same-product entitlement';
 end if;
 if (select count(*) from public.get_entitled_product_file('73000000-0000-0000-0000-000000000001')) <> 1 then
   raise exception 'download RPC should retain access through the second unrefunded order_item';
 end if;
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000002') then
   raise exception 'refund of product A must not revoke product B';
 end if;
end $$;
reset role;

-- Refund 3: refund product A's second line. No unrefunded A line remains.
insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select '76000000-0000-0000-0000-000000000003',o.id,pr.id,o.customer_id,'BDT',2000,
 'approved','Refund second digital A line','digital-refund-test-03',
 '22000000-0000-0000-0000-000000000001',now()
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001'
  and pr.status='partially_refunded';

insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000003','75000000-0000-0000-0000-000000000002',
        '11000000-0000-0000-0000-000000000001',2000);
insert into public.refund_events(refund_request_id,actor_id,event_type,from_status,to_status,note)
values ('76000000-0000-0000-0000-000000000003','22000000-0000-0000-0000-000000000001',
        'approved','requested','approved','Approved second A line refund');

set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_mark_refund_processing('76000000-0000-0000-0000-000000000003','Third provider processing test');
select public.admin_complete_refund_request(
 '76000000-0000-0000-0000-000000000003','DIGITAL-REFUND-003','Confirmed second A line refund'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001') then
   raise exception 'product A access must end when all its order lines are fully refunded';
 end if;
 begin
   perform * from public.get_entitled_product_file('73000000-0000-0000-0000-000000000001');
   raise exception 'download RPC unexpectedly returned product A after full product refund';
 exception when others then
   if sqlerrm='download RPC unexpectedly returned product A after full product refund' then raise; end if;
   if sqlerrm not like '%No active paid entitlement%' then raise; end if;
 end;
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000002') then
   raise exception 'product B must remain accessible while its own line remains paid';
 end if;
end $$;
reset role;

-- Rejected, failed and cancelled refund records for product B must not
-- revoke digital entitlement. These non-completed states are not settlements.
insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select '76000000-0000-0000-0000-000000000005',o.id,pr.id,o.customer_id,'BDT',500,
 'rejected','Rejected test refund','digital-refund-test-05',
 '22000000-0000-0000-0000-000000000001',now()
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001';
insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000005','75000000-0000-0000-0000-000000000003',
        '11000000-0000-0000-0000-000000000002',500);

insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,failure_reason
)
select '76000000-0000-0000-0000-000000000006',o.id,pr.id,o.customer_id,'BDT',500,
 'failed','Failed test refund','digital-refund-test-06','Provider settlement failed'
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001';
insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000006','75000000-0000-0000-0000-000000000003',
        '11000000-0000-0000-0000-000000000002',500);

insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key
)
select '76000000-0000-0000-0000-000000000007',o.id,pr.id,o.customer_id,'BDT',500,
 'cancelled','Cancelled test refund','digital-refund-test-07'
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001';
insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000007','75000000-0000-0000-0000-000000000003',
        '11000000-0000-0000-0000-000000000002',500);

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if not public.can_read_digital_product_file('73000000-0000-0000-0000-000000000002') then
   raise exception 'rejected, failed or cancelled refund records must not revoke product B access';
 end if;
end $$;
reset role;

-- Refund 4: complete product B's line. The whole order is now refunded.
insert into public.refund_requests(
 id,order_id,payment_record_id,customer_id,currency,amount_minor,status,reason,
 customer_idempotency_key,reviewed_by,reviewed_at
)
select '76000000-0000-0000-0000-000000000004',o.id,pr.id,o.customer_id,'BDT',4000,
 'approved','Refund digital B line','digital-refund-test-04',
 '22000000-0000-0000-0000-000000000001',now()
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='74000000-0000-0000-0000-000000000001'
  and pr.status='partially_refunded';

insert into public.refund_request_lines(refund_request_id,order_item_id,seller_id,gross_refund_minor)
values ('76000000-0000-0000-0000-000000000004','75000000-0000-0000-0000-000000000003',
        '11000000-0000-0000-0000-000000000002',4000);
insert into public.refund_events(refund_request_id,actor_id,event_type,from_status,to_status,note)
values ('76000000-0000-0000-0000-000000000004','22000000-0000-0000-0000-000000000001',
        'approved','requested','approved','Approved B line refund');

set role authenticated;
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_mark_refund_processing('76000000-0000-0000-0000-000000000004','Fourth provider processing test');
select public.admin_complete_refund_request(
 '76000000-0000-0000-0000-000000000004','DIGITAL-REFUND-004','Confirmed B line refund'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 if public.can_read_digital_product_file('73000000-0000-0000-0000-000000000001')
    or public.can_read_digital_product_file('73000000-0000-0000-0000-000000000002') then
   raise exception 'all digital access must end after every order line is fully refunded';
 end if;
 if (select status from public.payment_records where order_id='74000000-0000-0000-0000-000000000001') <> 'refunded' then
   raise exception 'payment status must become refunded after cumulative full refund';
 end if;
end $$;
reset role;

select 'digital refund entitlement runtime checks passed' as result;
