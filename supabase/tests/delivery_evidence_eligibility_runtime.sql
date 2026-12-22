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
  'Service evidence fixture description','test',6000,'BDT','service','published')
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

-- The seven-day digital-product filing deadline also applies to accessed files
-- routed to exception review. Test both customer request and Admin revalidation.
begin;
update public.orders
   set created_at=now()-interval '7 days'-interval '1 microsecond'
 where id=(select order_id from delivery_test_orders where kind='digital');
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $expired_accessed_digital_request$
begin
 begin
  perform public.request_order_refund_items(
   (select payment_id from delivery_test_payments where kind='digital'),
   jsonb_build_array(jsonb_build_object(
    'order_item_id',(select item_id from delivery_test_items where kind='digital'),
    'amount_minor',100
   )),
   'accessed digital item after deadline'
  );
  raise exception 'Accessed digital item refund request after seven-day deadline unexpectedly succeeded';
 exception when others then
  if sqlerrm='Accessed digital item refund request after seven-day deadline unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%Digital product refund requests must be submitted within 7 days%' then raise; end if;
 end;
end
$expired_accessed_digital_request$;
reset role;
update public.refund_requests
   set eligibility_checked_at=now()
 where order_id=(select order_id from delivery_test_orders where kind='digital');
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $expired_accessed_digital_admin_review$
begin
 begin
  perform public.admin_review_order_refund(
   (select id from public.refund_requests
     where order_id=(select order_id from delivery_test_orders where kind='digital')
     order by created_at limit 1),
   'approved','Review deadline regression test'
  );
  raise exception 'Admin approved accessed digital refund filed after deadline';
 exception when others then
  if sqlerrm='Admin approved accessed digital refund filed after deadline' then raise; end if;
  if sqlerrm not like '%Digital product refund request was filed after the seven-day deadline%' then raise; end if;
 end;
end
$expired_accessed_digital_admin_review$;
reset role;
rollback;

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

-- A mixed request must be rejected: the accessed digital line requires
-- exception review, while the untouched service line remains standard.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $mixed_reject$
begin
 begin
  perform public.request_order_refund_items(
   (select payment_id from delivery_test_payments where kind='mixed'),
   jsonb_build_array(
    jsonb_build_object('order_item_id',(select item_id from delivery_test_items where kind='mixed_digital'),'amount_minor',100),
    jsonb_build_object('order_item_id',(select item_id from delivery_test_items where kind='mixed_service'),'amount_minor',100)
   ),
   'mixed cart item-level eligibility test'
  );
  raise exception 'Mixed standard and exception allocation unexpectedly succeeded';
 exception when others then
  if sqlerrm='Mixed standard and exception allocation unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%exactly one order item%' then raise; end if;
 end;
end $mixed_reject$;

-- Separate per-item requests preserve the correct review path for each line.
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='mixed'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='mixed_digital'),
  'amount_minor',100
 )),
 'accessed digital item exception review'
);
select public.request_order_refund_items(
 (select payment_id from delivery_test_payments where kind='mixed'),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from delivery_test_items where kind='mixed_service'),
  'amount_minor',100
 )),
 'untouched service item standard review'
);
reset role;
do $mixed_review$
begin
 if (select count(*) from public.refund_requests
      where order_id='71000000-0000-0000-0000-000000000005')<>2 then
   raise exception 'Expected separate item-level refund requests for mixed cart';
 end if;
 if (select count(*) from public.refund_requests
      where order_id='71000000-0000-0000-0000-000000000005'
        and review_class='exception_review')<>1
    or (select count(*) from public.refund_requests
      where order_id='71000000-0000-0000-0000-000000000005'
        and review_class='standard')<>1 then
   raise exception 'Mixed cart items were not routed to their separate review classes';
 end if;
 if (select count(*) from public.refund_request_items rri
      join public.refund_requests rr on rr.id=rri.refund_request_id
      where rr.order_id='71000000-0000-0000-0000-000000000005'
        and rri.eligibility_class='exception_review'
        and rri.delivery_type_snapshot='digital_file')<>1
    or (select count(*) from public.refund_request_items rri
      join public.refund_requests rr on rr.id=rri.refund_request_id
      where rr.order_id='71000000-0000-0000-0000-000000000005'
        and rri.eligibility_class='standard'
        and rri.delivery_type_snapshot='service')<>1 then
   raise exception 'Per-item refund eligibility snapshots are incorrect';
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


-- Settled item refund revokes only that item's digital entitlement in a
-- multi-product order. This test simulates the trusted completion state by
-- updating the disposable refund row as the database owner; it does not call
-- or enable the intentionally disabled refund-completion RPC.
insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values
 ('72000000-0000-0000-0000-000000000031','11000000-0000-0000-0000-000000000001',
  'Refund entitlement item A','refund-entitlement-item-a','Refund test A summary',
  'Refund test A description','test',3000,'BDT','digital_file','published'),
 ('72000000-0000-0000-0000-000000000032','11000000-0000-0000-0000-000000000001',
  'Refund entitlement item B','refund-entitlement-item-b','Refund test B summary',
  'Refund test B description','test',4000,'BDT','digital_file','published')
on conflict(id) do nothing;

insert into public.product_files(product_id,bucket_id,object_path,original_name,mime_type,byte_size,uploaded_by)
values
 ('72000000-0000-0000-0000-000000000031','takiya-product-files',
  '72000000-0000-0000-0000-000000000031/refund-a.pdf','refund-a.pdf','application/pdf',1024,
  '11000000-0000-0000-0000-000000000001'),
 ('72000000-0000-0000-0000-000000000032','takiya-product-files',
  '72000000-0000-0000-0000-000000000032/refund-b.pdf','refund-b.pdf','application/pdf',1024,
  '11000000-0000-0000-0000-000000000001')
on conflict(product_id) do nothing;

-- Disposable Storage rows exercise the actual RLS policy, not only its helper.
insert into storage.objects(bucket_id,name,metadata)
values
 ('takiya-product-files','72000000-0000-0000-0000-000000000031/refund-a.pdf',
  jsonb_build_object('mimetype','application/pdf','size',1024)),
 ('takiya-product-files','72000000-0000-0000-0000-000000000031/unlisted-extra.pdf',
  jsonb_build_object('mimetype','application/pdf','size',1024)),
 ('takiya-product-files','72000000-0000-0000-0000-000000000032/refund-b.pdf',
  jsonb_build_object('mimetype','application/pdf','size',1024))
on conflict(bucket_id,name) do update set metadata=excluded.metadata;

GRANT SELECT ON storage.objects TO authenticated;

create temporary table refund_entitlement_order(order_id uuid not null);
create temporary table refund_entitlement_items(product_id uuid primary key,item_id uuid not null);
create temporary table refund_entitlement_payment(payment_id uuid not null);
grant select,insert on refund_entitlement_order,refund_entitlement_items to authenticated;
grant select on refund_entitlement_order,refund_entitlement_items,refund_entitlement_payment to service_role;
grant select,insert on refund_entitlement_payment to service_role;
grant select on refund_entitlement_payment to authenticated;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into refund_entitlement_order
select public.create_order(
 '[{"product_id":"72000000-0000-0000-0000-000000000031","quantity":1},
   {"product_id":"72000000-0000-0000-0000-000000000032","quantity":1}]'::jsonb
);
insert into refund_entitlement_items(product_id,item_id)
select oi.product_id,oi.id from public.order_items oi
where oi.order_id=(select order_id from refund_entitlement_order);
reset role;

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into refund_entitlement_payment
select public.record_verified_order_payment(
 (select order_id from refund_entitlement_order),
 'test-provider','REFUND-ENTITLEMENT-MULTI-0001',7000,7000,'BDT'
);
reset role;

-- Before refund settlement, only the exact product_files object path is readable.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $before_item_refund$
begin
 if not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000031','72000000-0000-0000-0000-000000000031/refund-a.pdf')
    or not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000032','72000000-0000-0000-0000-000000000032/refund-b.pdf') then
  raise exception 'Paid multi-product order did not grant both digital entitlements';
 end if;
 if public.can_read_digital_product_file('72000000-0000-0000-0000-000000000031','72000000-0000-0000-0000-000000000031/unlisted-extra.pdf') then
  raise exception 'Buyer could read an unregistered extra object inside an entitled product folder';
 end if;
 if (select count(*) from storage.objects
      where bucket_id='takiya-product-files'
        and name='72000000-0000-0000-0000-000000000031/refund-a.pdf')<>1
    or (select count(*) from storage.objects
      where bucket_id='takiya-product-files'
        and name='72000000-0000-0000-0000-000000000031/unlisted-extra.pdf')<>0
    or (select count(*) from storage.objects
      where bucket_id='takiya-product-files'
        and name='72000000-0000-0000-0000-000000000032/refund-b.pdf')<>1 then
  raise exception 'Storage RLS did not restrict buyer reads to the exact registered object';
 end if;
end $before_item_refund$;

select public.request_order_refund_items(
 (select payment_id from refund_entitlement_payment),
 jsonb_build_array(jsonb_build_object(
  'order_item_id',(select item_id from refund_entitlement_items
                    where product_id='72000000-0000-0000-0000-000000000031'),
  'amount_minor',3000
 )),
 'refund only digital product A'
);
reset role;

-- Simulate a completed external settlement in disposable CI only. The actual
-- completion RPC remains hard-disabled and ungranted.
update public.refund_requests
   set status='completed',
       approved_by='22000000-0000-0000-0000-000000000001',
       reviewed_at=now(),
       review_reason='Disposable entitlement approval fixture',
       completed_by='22000000-0000-0000-0000-000000000002',
       completed_at=now(),
       completion_reason='Disposable entitlement regression fixture',
       provider_reference='CI-ENTITLEMENT-REFUND-0001',
       proof_reference='evidence:ci-entitlement-refund-0001'
 where order_id=(select order_id from refund_entitlement_order);

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $after_item_refund$
begin
 if public.can_read_digital_product_file('72000000-0000-0000-0000-000000000031','72000000-0000-0000-0000-000000000031/refund-a.pdf') then
  raise exception 'Settled refund did not revoke refunded product Storage predicate';
 end if;
 if not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000032','72000000-0000-0000-0000-000000000032/refund-b.pdf') then
  raise exception 'Settled refund incorrectly revoked another product in the same order';
 end if;
 if (select count(*) from storage.objects
      where bucket_id='takiya-product-files'
        and name='72000000-0000-0000-0000-000000000031/refund-a.pdf')<>0
    or (select count(*) from storage.objects
      where bucket_id='takiya-product-files'
        and name='72000000-0000-0000-0000-000000000032/refund-b.pdf')<>1 then
  raise exception 'Storage RLS did not revoke only the refunded product object';
 end if;
 begin
  perform * from public.get_entitled_product_file('72000000-0000-0000-0000-000000000031');
  raise exception 'Settled refunded product still resolved a private file';
 exception when others then
  if sqlerrm='Settled refunded product still resolved a private file' then raise; end if;
  if sqlerrm not like '%No paid entitlement or file available%' then raise; end if;
 end;
 if not exists(
  select 1 from public.get_entitled_product_file('72000000-0000-0000-0000-000000000032')
 ) then
  raise exception 'Non-refunded product lost its private file entitlement';
 end if;
end $after_item_refund$;
reset role;

select 'delivery evidence and refund-aware entitlement runtime checks passed' as result;
