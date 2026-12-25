\set ON_ERROR_STOP on
-- Delivery evidence runtime tests. Disposable PostgreSQL CI only.
-- Requires canonical migrations 001-013, payment earning fixtures, refund lifecycle
-- draft, and delivery evidence draft. Never run against a hosted project.

do $$
begin
  if not exists(select 1 from auth.users where id='21000000-0000-0000-0000-000000000001')
     or not exists(select 1 from auth.users where id='11000000-0000-0000-0000-000000000001')
     or not exists(select 1 from auth.users where id='22000000-0000-0000-0000-000000000001') then
    raise exception 'Expected customer, seller and admin fixtures are missing';
  end if;
  if has_table_privilege('anon','public.digital_access_grants','select')
     or has_table_privilege('anon','public.digital_access_grants','insert')
     or has_table_privilege('authenticated','public.digital_access_grants','insert')
     or has_table_privilege('authenticated','public.digital_access_grants','update')
     or has_table_privilege('authenticated','public.digital_access_grants','delete')
     or has_table_privilege('authenticated','public.service_delivery_events','insert')
     or has_table_privilege('authenticated','public.service_delivery_events','update')
     or has_table_privilege('authenticated','public.service_delivery_events','delete') then
    raise exception 'Delivery evidence tables expose direct client writes';
  end if;
  if has_function_privilege('anon','public.record_digital_access_grant(uuid,text,text)','execute')
     or has_function_privilege('authenticated','public.record_digital_access_grant(uuid,text,text)','execute') then
    raise exception 'Browser role can execute trusted digital access grant RPC';
  end if;
  if not has_function_privilege('service_role','public.record_digital_access_grant(uuid,text,text)','execute') then
    raise exception 'Trusted backend role cannot execute digital access grant RPC';
  end if;
end $$;

insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values
 ('72000000-0000-0000-0000-000000000021','11000000-0000-0000-0000-000000000001',
  'Evidence digital item','evidence-digital-item','Digital evidence fixture summary',
  'Digital evidence fixture description','test',5000,'BDT','digital_file','published'),
 ('72000000-0000-0000-0000-000000000022','11000000-0000-0000-0000-000000000001',
  'Evidence service item','evidence-service-item','Service evidence fixture summary',
  'Service evidence fixture description','test',6000,'BDT','service','published'),
 ('72000000-0000-0000-0000-000000000023','11000000-0000-0000-0000-000000000001',
  'Evidence sibling digital item','evidence-sibling-digital-item','Sibling digital fixture summary',
  'Sibling digital fixture description','test',5000,'BDT','digital_file','published')
on conflict(id) do nothing;

create temporary table delivery_test_orders(kind text primary key,order_id uuid not null);
create temporary table delivery_test_items(kind text primary key,item_id uuid not null);
create temporary table delivery_test_payments(kind text primary key,payment_id uuid not null);
grant select,insert on delivery_test_orders to authenticated;
grant select,insert on delivery_test_items to authenticated;
grant select on delivery_test_orders,delivery_test_items to service_role;
grant select on delivery_test_payments to authenticated;
grant select,insert on delivery_test_payments to service_role;

-- Customer checkout snapshots the delivery type read from the published product.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into delivery_test_orders(kind,order_id)
values('digital',public.create_order('[{"product_id":"72000000-0000-0000-0000-000000000021","quantity":1}]'::jsonb));
insert into delivery_test_orders(kind,order_id)
values('service',public.create_order('[{"product_id":"72000000-0000-0000-0000-000000000022","quantity":1}]'::jsonb));
insert into delivery_test_items(kind,item_id)
select 'digital',oi.id from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='digital');
insert into delivery_test_items(kind,item_id)
select 'service',oi.id from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='service');
reset role;

do $$
begin
 if (select oi.delivery_type_snapshot from public.order_items oi
      where oi.order_id=(select order_id from delivery_test_orders where kind='digital'))<>'digital_file'
    or (select oi.delivery_type_snapshot from public.order_items oi
      where oi.order_id=(select order_id from delivery_test_orders where kind='service'))<>'service' then
   raise exception 'Checkout did not snapshot delivery types';
 end if;
end $$;

-- Later seller product edits must not rewrite the historical order item snapshot.
update public.products set delivery_type='service'
 where id='72000000-0000-0000-0000-000000000021';
do $$
begin
 if (select oi.delivery_type_snapshot from public.order_items oi
      where oi.order_id=(select order_id from delivery_test_orders where kind='digital'))<>'digital_file' then
   raise exception 'Product edit rewrote historical order-item delivery snapshot';
 end if;
 begin
   update public.order_items set delivery_type_snapshot='service'
    where order_id=(select order_id from delivery_test_orders where kind='digital');
   raise exception 'Order-item delivery snapshot update unexpectedly succeeded';
 exception when others then
   if sqlerrm='Order-item delivery snapshot update unexpectedly succeeded' then raise; end if;
   if sqlerrm not like '%snapshots are immutable%' then raise; end if;
 end;
end $$;

-- Attach private file metadata for the historical digital-file order.
insert into public.product_files(product_id,bucket_id,object_path,original_name,mime_type,byte_size,uploaded_by)
values('72000000-0000-0000-0000-000000000021','takiya-product-files',
       '72000000-0000-0000-0000-000000000021/evidence.pdf','evidence.pdf',
       'application/pdf',1024,'11000000-0000-0000-0000-000000000001')
on conflict(product_id) do nothing;

-- Restore current listing type after testing immutable historical snapshots.
update public.products set delivery_type='digital_file'
 where id='72000000-0000-0000-0000-000000000021';
insert into public.product_files(product_id,bucket_id,object_path,original_name,mime_type,byte_size,uploaded_by)
values('72000000-0000-0000-0000-000000000023','takiya-product-files',
       '72000000-0000-0000-0000-000000000023/sibling.pdf','sibling.pdf',
       'application/pdf',2048,'11000000-0000-0000-0000-000000000001')
on conflict(product_id) do nothing;


-- Mark both orders paid through the trusted payment RPC in disposable CI only.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'digital',public.record_verified_order_payment(
 (select order_id from delivery_test_orders where kind='digital'),
 'test-provider','DELIVERY-EVIDENCE-DIGITAL-0001',5000,5000,'BDT'
);
insert into delivery_test_payments(kind,payment_id)
select 'service',public.record_verified_order_payment(
 (select order_id from delivery_test_orders where kind='service'),
 'test-provider','DELIVERY-EVIDENCE-SERVICE-0001',6000,6000,'BDT'
);
-- The access-grant RPC must accept only the trusted backend role and persist the
-- immutable event before the application returns a signed URL.
select public.record_digital_access_grant(
 (select item_id from delivery_test_items where kind='digital'),
 'backend-request-delivery-0001','file-version-sha256-00000001'
);
reset role;

do $$
begin
 if (select count(*) from public.digital_access_grants
      where order_item_id=(select oi.id from public.order_items oi
       where oi.order_id=(select order_id from delivery_test_orders where kind='digital')))<>1 then
   raise exception 'Trusted backend access grant was not recorded';
 end if;
 if (select customer_id from public.digital_access_grants
      where order_item_id=(select oi.id from public.order_items oi
       where oi.order_id=(select order_id from delivery_test_orders where kind='digital')))
      <>'21000000-0000-0000-0000-000000000001' then
   raise exception 'Digital access grant customer attribution is incorrect';
 end if;
end $$;

-- Confirm the successful trusted access grant did not alter payment eligibility.
-- Run this fixture assertion as the migration/test owner: service_role intentionally
-- has no direct table SELECT grant on payment_records.
do $assert$
begin
 if not exists (
   select 1 from public.payment_records pr
   join delivery_test_payments dp on dp.payment_id=pr.id
   where dp.kind='digital' and pr.status in ('verified','partially_refunded')
 ) then
   raise exception 'Digital fixture payment lost refundable status after successful access grant';
 end if;
end $assert$;

-- A pending refund reserves the order: a later signed-URL grant must fail closed.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='digital'),
 jsonb_build_array(jsonb_build_object(
   'order_item_id',(select item_id from delivery_test_items where kind='digital'),
   'amount_minor',100
 )),
 'downloaded product complaint review'
);
reset role;

do $$
begin
 if (select review_class from public.refund_requests
      where order_id=(select order_id from delivery_test_orders where kind='digital'))<>'exception_review' then
   raise exception 'Downloaded digital item was not classified for special complaint review';
 end if;
end $$;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
do $$
begin
 begin
   perform public.record_digital_access_grant(
    (select item_id from delivery_test_items where kind='digital'),
    'backend-request-after-refund-0002','file-version-sha256-00000002');
   raise exception 'Digital access grant succeeded during refund reservation';
 exception when others then
   if sqlerrm='Digital access grant succeeded during refund reservation' then raise; end if;
   if sqlerrm not like '%refund is reserved or under review%' then raise; end if;
 end;
end $$;
reset role;

do $$
begin
 if (select count(*) from public.digital_access_grants
      where order_item_id=(select oi.id from public.order_items oi
       where oi.order_id=(select order_id from delivery_test_orders where kind='digital')))<>1 then
   raise exception 'A second digital access grant was recorded during refund reservation';
 end if;
end $$;

-- Service fulfilment: only assigned active seller may start, then complete once.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
select public.seller_record_service_event(
 (select item_id from delivery_test_items where kind='service'),
 'started','Seller began service delivery'
);
do $service_null_event$
declare
 v_message text;
begin
 begin
  perform public.seller_record_service_event(
   (select item_id from delivery_test_items where kind='service'),
   null,'Null event type must be rejected');
  raise exception 'Null service event type unexpectedly succeeded';
 exception when others then
  get stacked diagnostics v_message = message_text;
  if v_message='Null service event type unexpectedly succeeded' then raise; end if;
  if v_message not like '%Valid service event details are required%' then raise; end if;
 end;
end $service_null_event$;
do $service_duplicate$
declare
 v_message text;
begin
 perform public.seller_record_service_event(
  (select item_id from delivery_test_items where kind='service'),
  'started','Duplicate service start attempt');
 raise exception 'Duplicate service start unexpectedly succeeded';
exception when others then
 get stacked diagnostics v_message = message_text;
 if v_message='Duplicate service start unexpectedly succeeded' then raise; end if;
 if v_message not like '%already been started%' then raise; end if;
end $service_duplicate$;
select public.seller_record_service_event(
 (select item_id from delivery_test_items where kind='service'),
 'completed','Seller completed service delivery','evidence:service-completion-0001'
);
reset role;

do $$
begin
 if (select count(*) from public.service_delivery_events e
      join public.order_items oi on oi.id=e.order_item_id
     where oi.order_id=(select order_id from delivery_test_orders where kind='service'))<>2 then
   raise exception 'Service start/completion audit events are missing';
 end if;
end $$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $$
begin
 begin
   update public.service_delivery_events set note='tampered'
    where order_item_id=(select oi.id from public.order_items oi
      where oi.order_id=(select order_id from delivery_test_orders where kind='service'));
   raise exception 'Service audit event mutation unexpectedly succeeded';
 exception when others then
   if sqlerrm='Service audit event mutation unexpectedly succeeded' then raise; end if;
   if sqlerrm not like '%permission denied%' then raise; end if;
 end;
end $$;
reset role;

-- Legacy order items default to unknown and must not be accepted as service evidence.
-- Create an isolated paid legacy fixture without any refund reservation.
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('71000000-0000-0000-0000-000000000099',
       '21000000-0000-0000-0000-000000000001','paid','BDT',10001,0,10001);
insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor
) values(
 '71000000-0000-0000-0000-000000000099',
 '72000000-0000-0000-0000-000000000001',
 '11000000-0000-0000-0000-000000000001',
 'Legacy unknown delivery fixture',10001,1,10001
);
do $legacy_snapshot$
begin
 if (select delivery_type_snapshot from public.order_items
      where order_id='71000000-0000-0000-0000-000000000099')<>'unknown' then
   raise exception 'Legacy fixture did not retain unknown delivery type';
 end if;
end $legacy_snapshot$;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $legacy_delivery$
declare
 v_message text;
begin
 perform public.seller_record_service_event(
  (select id from public.order_items
    where order_id='71000000-0000-0000-0000-000000000099' limit 1),
  'started','Legacy unknown delivery must fail');
 raise exception 'Unknown legacy delivery type unexpectedly accepted';
exception when others then
 get stacked diagnostics v_message = message_text;
 if v_message='Unknown legacy delivery type unexpectedly accepted' then raise; end if;
 if v_message not like '%delivery type is unknown%' then raise; end if;
end $legacy_delivery$;
reset role;

-- Customers cannot write audit rows or mint access grants through the RPC.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$
begin
 begin
   perform public.record_digital_access_grant(
    (select oi.id from public.order_items oi
      where oi.order_id=(select order_id from delivery_test_orders where kind='digital')),
    'forged-browser-request-0001','file-version-sha256-00000002');
   raise exception 'Customer invoked trusted access grant RPC';
 exception when others then
   if sqlerrm='Customer invoked trusted access grant RPC' then raise; end if;
   if sqlerrm not like '%permission denied%' then raise; end if;
 end;
end $$;
reset role;

-- Mixed cart: one downloaded digital item plus one undelivered service item.
-- The current release draft must reject it rather than allocate refund value to
-- an ineligible line until item-level refund allocation is implemented.
insert into public.orders(
 id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor
) values(
 '71000000-0000-0000-0000-000000000005',
 '21000000-0000-0000-0000-000000000001',
 'pending_payment','BDT',11000,0,11000
);
insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,
 quantity,line_total_minor,delivery_type_snapshot
) values
 ('71000000-0000-0000-0000-000000000005','72000000-0000-0000-0000-000000000021',
  '11000000-0000-0000-0000-000000000001','Mixed digital line',5000,1,5000,'digital_file'),
 ('71000000-0000-0000-0000-000000000005','72000000-0000-0000-0000-000000000022',
  '11000000-0000-0000-0000-000000000001','Mixed service line',6000,1,6000,'service');

insert into delivery_test_items(kind,item_id)
select 'mixed_digital',id from public.order_items
where order_id='71000000-0000-0000-0000-000000000005'
  and delivery_type_snapshot='digital_file';
insert into delivery_test_items(kind,item_id)
select 'mixed_service',id from public.order_items
where order_id='71000000-0000-0000-0000-000000000005'
  and delivery_type_snapshot='service';

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'mixed',public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000005',
 'test-provider','DELIVERY-EVIDENCE-MIXED-0001',11000,11000,'BDT'
);
select public.record_digital_access_grant(
 (select item_id from delivery_test_items where kind='mixed_digital'),
 'backend-request-mixed-cart-0001','file-version-sha256-mixed-0001'
);
reset role;

-- One request may cover exactly one order item. A mixed-cart request is
-- rejected, then the buyer can submit separate requests for each product.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $single_item_request$
begin
 begin
  perform public.request_order_refund_items(
   (select payment_id from delivery_test_payments where kind='mixed'),
   jsonb_build_array(
    jsonb_build_object('order_item_id',(select item_id from delivery_test_items where kind='mixed_digital'),'amount_minor',100),
    jsonb_build_object('order_item_id',(select item_id from delivery_test_items where kind='mixed_service'),'amount_minor',100)
   ),
   'multi-item request must be rejected'
  );
  raise exception 'One refund request containing two products unexpectedly succeeded';
 exception when others then
  if sqlerrm='One refund request containing two products unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%exactly one order item%' then raise; end if;
 end;
end $single_item_request$;
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='mixed'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='mixed_digital'),
  'amount_minor',100
 )),
 'downloaded digital item exception review'
);
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='mixed'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='mixed_service'),
  'amount_minor',100
 )),
 'separate service item refund request'
);
reset role;
do $mixed_review$
declare
 v_digital_refund uuid;
 v_service_refund uuid;
begin
 select id into v_digital_refund from public.refund_requests
  where order_id='71000000-0000-0000-0000-000000000005'
    and customer_reason='downloaded digital item exception review';
 select id into v_service_refund from public.refund_requests
  where order_id='71000000-0000-0000-0000-000000000005'
    and customer_reason='separate service item refund request';
 if v_digital_refund is null or v_service_refund is null
    or v_digital_refund=v_service_refund then
   raise exception 'Separate product refund requests were not persisted independently';
 end if;
 if (select review_class from public.refund_requests where id=v_digital_refund)<>'exception_review'
    or (select review_class from public.refund_requests where id=v_service_refund)<>'standard' then
   raise exception 'Per-item eligibility was not independently classified';
 end if;
 if (select count(*) from public.refund_request_items where refund_request_id=v_digital_refund)<>1
    or (select count(*) from public.refund_request_items where refund_request_id=v_service_refund)<>1
    or (select order_item_id from public.refund_request_items where refund_request_id=v_digital_refund)
       =(select order_item_id from public.refund_request_items where refund_request_id=v_service_refund) then
   raise exception 'Each refund request must contain exactly its own distinct order item';
 end if;
end $mixed_review$;

-- Exercise the real refund-request RPC at the exact Dhaka-local seven-day
-- boundary and one microsecond beyond it. now() is transaction-stable here.
begin;
insert into public.orders(
 id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor,created_at
) values(
 '71000000-0000-0000-0000-000000000006',
 '21000000-0000-0000-0000-000000000001',
 'pending_payment','BDT',5000,0,5000,now()-interval '7 days'
);
insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,
 quantity,line_total_minor,delivery_type_snapshot
) values(
 '71000000-0000-0000-0000-000000000006',
 '72000000-0000-0000-0000-000000000021',
 '11000000-0000-0000-0000-000000000001',
 'Exact seven-day boundary digital line',5000,1,5000,'digital_file'
);
insert into delivery_test_items(kind,item_id)
select 'exact_boundary',id from public.order_items
where order_id='71000000-0000-0000-0000-000000000006';
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'exact_boundary',public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000006',
 'test-provider','REFUND-DHAKA-BOUNDARY-0001',5000,5000,'BDT'
);
reset role;
set timezone='America/Los_Angeles';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='exact_boundary'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='exact_boundary'),
  'amount_minor',100
 )),
 'exact Dhaka seven-day deadline'
);
do $exact_boundary$
begin
 if (select review_class from public.refund_requests
      where order_id='71000000-0000-0000-0000-000000000006')<>'standard' then
  raise exception 'Exact inclusive seven-day deadline was not accepted as standard';
 end if;
end $exact_boundary$;
reset role;
commit;

begin;
insert into public.orders(
 id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor,created_at
) values(
 '71000000-0000-0000-0000-000000000007',
 '21000000-0000-0000-0000-000000000001',
 'pending_payment','BDT',5000,0,5000,now()-interval '7 days'-interval '1 microsecond'
);
insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,
 quantity,line_total_minor,delivery_type_snapshot
) values(
 '71000000-0000-0000-0000-000000000007',
 '72000000-0000-0000-0000-000000000021',
 '11000000-0000-0000-0000-000000000001',
 'Expired seven-day digital line',5000,1,5000,'digital_file'
);
insert into delivery_test_items(kind,item_id)
select 'expired_boundary',id from public.order_items
where order_id='71000000-0000-0000-0000-000000000007';
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'expired_boundary',public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000007',
 'test-provider','REFUND-DHAKA-EXPIRED-0001',5000,5000,'BDT'
);
reset role;
set timezone='UTC';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $expired_boundary$
begin
 begin
  perform public.request_order_refund_items(
   (select payment_id from delivery_test_payments where kind='expired_boundary'),
   jsonb_build_array(jsonb_build_object(
    'order_item_id',(select item_id from delivery_test_items where kind='expired_boundary'),
    'amount_minor',100
   )),
   'one microsecond after the deadline'
  );
  raise exception 'Refund request one microsecond after deadline unexpectedly succeeded';
 exception when others then
  if sqlerrm='Refund request one microsecond after deadline unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%Digital product refund requests must be submitted within 7 days%' then raise; end if;
 end;
end $expired_boundary$;
reset role;
commit;

-- Isolated buyer avoids entitlements from earlier fixtures using the same products.
insert into auth.users(id,raw_user_meta_data)
values ('21000000-0000-0000-0000-000000000099','{"display_name":"Refund Isolation Customer"}')
on conflict(id) do nothing;

-- Real Storage RLS regression: settle a refund for one of two digital
-- order items. Only the refunded item's object must disappear for the buyer.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000099',false);
insert into delivery_test_orders(kind,order_id)
values('two_digital',public.create_order(
 '[{"product_id":"72000000-0000-0000-0000-000000000021","quantity":1},
   {"product_id":"72000000-0000-0000-0000-000000000023","quantity":1}]'::jsonb
));
insert into delivery_test_items(kind,item_id)
select 'two_digital_first',oi.id from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='two_digital')
  and oi.product_id='72000000-0000-0000-0000-000000000021';
insert into delivery_test_items(kind,item_id)
select 'two_digital_sibling',oi.id from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='two_digital')
  and oi.product_id='72000000-0000-0000-0000-000000000023';
reset role;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'two_digital',public.record_verified_order_payment(
 (select order_id from delivery_test_orders where kind='two_digital'),
 'test-provider','DELIVERY-TWO-DIGITAL-0001',10000,10000,'BDT'
);
reset role;

-- Seed Storage catalog rows as the disposable database owner; the buyer checks
-- below still run under authenticated role and exercise the actual RLS policy.
set role postgres;
insert into storage.objects(bucket_id,name,metadata)
values
 ('takiya-product-files','72000000-0000-0000-0000-000000000021/evidence.pdf','{"mimetype":"application/pdf"}'::jsonb),
 ('takiya-product-files','72000000-0000-0000-0000-000000000023/sibling.pdf','{"mimetype":"application/pdf"}'::jsonb)
on conflict(bucket_id,name) do nothing;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000099',false);
do $storage_before_refund$
begin
 if (select count(*) from storage.objects
      where bucket_id='takiya-product-files'
        and name in (
          '72000000-0000-0000-0000-000000000021/evidence.pdf',
          '72000000-0000-0000-0000-000000000023/sibling.pdf'
        ))<>2 then
   raise exception 'Buyer must see both digital files before item refund settlement';
 end if;
end $storage_before_refund$;
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='two_digital'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='two_digital_first'),
  'amount_minor',5000
 )),
 'refund first digital product only'
);
reset role;

-- Simulate an externally settled refund in disposable CI only; no provider call.
update public.refund_requests
 set status='completed',
     approved_by='22000000-0000-0000-0000-000000000001',
     reviewed_at=now(),
     completed_by='22000000-0000-0000-0000-000000000002',
     completed_at=now(),
     completion_reason='CI simulated settlement',
     provider_reference='CI-STORAGE-REFUND-0001',
     proof_reference='CI-proof-storage-refund-0001'
 where order_id=(select order_id from delivery_test_orders where kind='two_digital')
   and customer_reason='refund first digital product only';


-- Assert the refund-to-order-item relation and exact predicate independently
-- before exercising Storage RLS; distinguish predicate bugs from policy bypass.
do $refund_entitlement_diagnostic$
declare v_item uuid; v_status text;
begin
  select item_id into v_item from delivery_test_items where kind='two_digital_first';
  select rr.status into v_status
  from public.refund_request_items rri
  join public.refund_requests rr on rr.id=rri.refund_request_id
  where rri.order_item_id=v_item;
  if v_status is distinct from 'completed' then
    raise exception 'CI refund fixture did not settle exact item: item %, status %',v_item,v_status;
  end if;
  if public.can_read_digital_product_file(
    '72000000-0000-0000-0000-000000000021',
    '72000000-0000-0000-0000-000000000021/evidence.pdf'
  ) then
    raise exception 'Refund-aware predicate still grants refunded item: item %, status %',v_item,v_status;
  end if;
end $refund_entitlement_diagnostic$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000099',false);
do $storage_after_refund$
begin
 if exists(select 1 from storage.objects
    where bucket_id='takiya-product-files'
      and name='72000000-0000-0000-0000-000000000021/evidence.pdf') then
   raise exception 'Settled-refunded digital item remains readable through Storage RLS';
 end if;
 if not exists(select 1 from storage.objects
    where bucket_id='takiya-product-files'
      and name='72000000-0000-0000-0000-000000000023/sibling.pdf') then
   raise exception 'Non-refunded sibling digital item lost Storage access';
 end if;
 begin
   perform * from public.get_entitled_product_file('72000000-0000-0000-0000-000000000021');
   raise exception 'Entitlement RPC unexpectedly returned a settled-refunded product file';
 exception when others then
   if sqlerrm='Entitlement RPC unexpectedly returned a settled-refunded product file' then raise; end if;
   if sqlerrm not like '%No paid entitlement or file available%' then raise; end if;
 end;
 if not exists(select 1 from public.get_entitled_product_file('72000000-0000-0000-0000-000000000023')) then
   raise exception 'Entitlement RPC failed to retain the sibling product file';
 end if;
end $storage_after_refund$;
reset role;




-- Refund reservations are item-scoped: a refund for one line must not block
-- delivery evidence or digital access for a different line in the same order.
-- First, refund the digital line and prove the sibling service line can start.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into delivery_test_orders(kind,order_id)
values('scope_digital_refund',public.create_order(
 '[{"product_id":"72000000-0000-0000-0000-000000000022","quantity":1},
   {"product_id":"72000000-0000-0000-0000-000000000023","quantity":1}]'::jsonb
));
insert into delivery_test_items(kind,item_id)
select 'scope_digital_refund_service',oi.id
from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='scope_digital_refund')
  and oi.delivery_type_snapshot='service';
insert into delivery_test_items(kind,item_id)
select 'scope_digital_refund_digital',oi.id
from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='scope_digital_refund')
  and oi.delivery_type_snapshot='digital_file';
reset role;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'scope_digital_refund',public.record_verified_order_payment(
 (select order_id from delivery_test_orders where kind='scope_digital_refund'),
 'test-provider','DELIVERY-SCOPE-DIGITAL-REFUND-0001',11000,11000,'BDT'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='scope_digital_refund'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='scope_digital_refund_digital'),
  'amount_minor',100
 )),
 'refund digital item only; preserve service sibling'
);
reset role;

-- The refunded digital item itself must remain blocked.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
do $refunded_digital_stays_blocked$
begin
 begin
  perform public.record_digital_access_grant(
   (select item_id from delivery_test_items where kind='scope_digital_refund_digital'),
   'backend-request-refunded-digital-0001','file-version-refunded-digital-0001'
  );
  raise exception 'Access grant unexpectedly succeeded for the refunded digital item';
 exception when others then
  if sqlerrm='Access grant unexpectedly succeeded for the refunded digital item' then raise; end if;
  if sqlerrm not like '%this item refund is reserved or under review%' then raise; end if;
 end;
end $refunded_digital_stays_blocked$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
select public.seller_record_service_event(
 (select item_id from delivery_test_items where kind='scope_digital_refund_service'),
 'started','Start unaffected service sibling after digital refund'
);
reset role;

-- Then reverse the scenario: refund the service line and prove the sibling
-- digital line can still receive a trusted access grant.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into delivery_test_orders(kind,order_id)
values('scope_service_refund',public.create_order(
 '[{"product_id":"72000000-0000-0000-0000-000000000022","quantity":1},
   {"product_id":"72000000-0000-0000-0000-000000000023","quantity":1}]'::jsonb
));
insert into delivery_test_items(kind,item_id)
select 'scope_service_refund_service',oi.id
from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='scope_service_refund')
  and oi.delivery_type_snapshot='service';
insert into delivery_test_items(kind,item_id)
select 'scope_service_refund_digital',oi.id
from public.order_items oi
where oi.order_id=(select order_id from delivery_test_orders where kind='scope_service_refund')
  and oi.delivery_type_snapshot='digital_file';
reset role;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into delivery_test_payments(kind,payment_id)
select 'scope_service_refund',public.record_verified_order_payment(
 (select order_id from delivery_test_orders where kind='scope_service_refund'),
 'test-provider','DELIVERY-SCOPE-SERVICE-REFUND-0001',11000,11000,'BDT'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='scope_service_refund'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='scope_service_refund_service'),
  'amount_minor',100
 )),
 'refund service item only; preserve digital sibling'
);
reset role;

-- The refunded service item itself must remain blocked.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $refunded_service_stays_blocked$
begin
 begin
  perform public.seller_record_service_event(
   (select item_id from delivery_test_items where kind='scope_service_refund_service'),
   'started','Refunded service item must remain blocked'
  );
  raise exception 'Service event unexpectedly succeeded for the refunded service item';
 exception when others then
  if sqlerrm='Service event unexpectedly succeeded for the refunded service item' then raise; end if;
  if sqlerrm not like '%this item refund is reserved or under review%' then raise; end if;
 end;
end $refunded_service_stays_blocked$;
reset role;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_digital_access_grant(
 (select item_id from delivery_test_items where kind='scope_service_refund_digital'),
 'backend-request-unrefunded-sibling-0001','file-version-sibling-sha256-0001'
);
reset role;

do $item_scoped_delivery$
begin
 if not exists(
   select 1 from public.service_delivery_events
   where order_item_id=(select item_id from delivery_test_items
                         where kind='scope_digital_refund_service')
     and event_type='started'
 ) then
   raise exception 'Refund on digital item blocked delivery of unrelated service sibling';
 end if;
 if not exists(
   select 1 from public.digital_access_grants
   where order_item_id=(select item_id from delivery_test_items
                         where kind='scope_service_refund_digital')
     and backend_request_id='backend-request-unrefunded-sibling-0001'
 ) then
   raise exception 'Refund on service item blocked digital access for unrelated sibling';
 end if;
end $item_scoped_delivery$;

select 'delivery evidence runtime checks passed' as result;
