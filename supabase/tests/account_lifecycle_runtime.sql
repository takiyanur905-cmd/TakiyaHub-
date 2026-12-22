\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data) values
 ('81000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle Customer"}'),
 ('82000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle Admin"}')
on conflict(id) do nothing;
select set_config('request.jwt.claim.role','service_role',true);
update public.profiles set role='admin',is_active=true
 where id='82000000-0000-0000-0000-000000000001';
-- Keep this synthetic account as the only active Admin for the last-Admin guard test.
update public.profiles set is_active=false,updated_at=now()
 where role='admin' and id<>'82000000-0000-0000-0000-000000000001' and is_active=true;

-- Customers cannot change their own account status; only an Admin can reactivate.
update public.profiles set is_active=false
 where id='81000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
do $lifecycle$ begin
  begin
    update public.profiles set is_active=true where id=auth.uid();
    raise exception 'Customer unexpectedly changed their own account status';
  exception when others then
    if sqlerrm='Customer unexpectedly changed their own account status' then raise; end if;
  end;
  if (select is_active from public.profiles where id=auth.uid()) is distinct from false then
    raise exception 'Customer account status changed without Admin approval';
  end if;
end $lifecycle$;
select public.request_account_reactivation('Please restore my account access');

-- A customer may submit a request but cannot approve or reject it, even when
-- the request ID belongs to that same customer.
do $customer_admin_review$ declare v_request uuid; begin
  select id into v_request from public.account_lifecycle_requests
   where user_id=auth.uid() and request_type='reactivation' and status='requested';
  if v_request is null then raise exception 'Expected pending customer reactivation request'; end if;
  begin
    perform public.admin_review_account_lifecycle_request(
      v_request,'approve','Customer must not approve own request'
    );
    raise exception 'Customer unexpectedly reviewed an account lifecycle request';
  exception when others then
    if sqlerrm='Customer unexpectedly reviewed an account lifecycle request' then raise; end if;
    if sqlerrm not like '%Admin permission required%' then raise; end if;
  end;
end $customer_admin_review$;

-- A customer cannot perform Admin actions.
do $$ begin
  begin
    perform public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Unauthorized action');
    raise exception 'Non-admin unexpectedly changed account status';
  exception when others then
    if sqlerrm='Non-admin unexpectedly changed account status' then raise; end if;
  end;
end $$;
reset role;

-- Admin approves reactivation and can suspend/reactivate with an audit record.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
-- The Admin RPC rejects unsupported decisions and too-short audit reasons.
do $admin_review_input$ declare v_request uuid; begin
  select id into v_request from public.account_lifecycle_requests
   where user_id='81000000-0000-0000-0000-000000000001'
     and request_type='reactivation' and status='requested';
  if v_request is null then raise exception 'Expected pending Admin review fixture'; end if;
  begin
    perform public.admin_review_account_lifecycle_request(v_request,'approve','bad');
    raise exception 'Admin review accepted an undersized reason';
  exception when others then
    if sqlerrm='Admin review accepted an undersized reason' then raise; end if;
    if sqlerrm not like '%between 5 and 500 characters%' then raise; end if;
  end;
  begin
    perform public.admin_review_account_lifecycle_request(v_request,'approved','Valid review reason');
    raise exception 'Admin review accepted an unsupported decision';
  exception when others then
    if sqlerrm='Admin review accepted an unsupported decision' then raise; end if;
    if sqlerrm not like '%Unsupported account request decision%' then raise; end if;
  end;
end $admin_review_input$;
select public.admin_review_account_lifecycle_request(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='reactivation' and status='requested'),
 'approve','Identity and ownership verified'
);
select public.admin_set_account_status('81000000-0000-0000-0000-000000000001',false,'Temporary Admin suspension');
select public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Suspension review completed');
do $$ begin
  begin
    perform public.admin_set_account_status('82000000-0000-0000-0000-000000000001',false,'Try to disable final Admin');
    raise exception 'Last active Admin was unexpectedly deactivated';
  exception when others then
    if sqlerrm='Last active Admin was unexpectedly deactivated' then raise; end if;
    if sqlerrm not like '%last active Admin%' then raise; end if;
  end;
end $$;
do $$ begin
  if (select is_active from public.profiles where id='81000000-0000-0000-0000-000000000001') is distinct from true then
    raise exception 'Admin reactivation failed';
  end if;
  if (select count(*) from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='admin_status_change' and status='completed')<>2 then
    raise exception 'Admin status changes were not audited';
  end if;
end $$;
reset role;

-- Deletion approval must impose a 30-day cooling-off period; owner can cancel it.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select public.request_account_deletion('I want my account permanently deleted');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
select public.admin_review_account_lifecycle_request(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='requested'),
 'approve','Deletion request verified; cooling-off begins'
);
do $$ begin
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion'
      and status='approved' and scheduled_for>=now()+interval '29 days') then
    raise exception 'Deletion approval did not enforce the 30-day cooling-off period';
  end if;
end $$;
reset role;
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
do $cooling_off$ begin
  if public.claim_account_deletion(
    (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='approved'),
    gen_random_uuid()
  ) is not null then
    raise exception 'Deletion worker bypassed the 30-day cooling-off period';
  end if;
end $cooling_off$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select public.cancel_account_deletion(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='approved')
);
do $$ begin
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='cancelled') then
    raise exception 'Owner could not cancel pending deletion';
  end if;
end $$;
reset role;
select set_config('request.jwt.claim.role','service_role',true);
insert into public.account_lifecycle_requests(user_id,request_type,status,reason,completed_at)
values('81000000-0000-0000-0000-000000000001','deletion','completed','Completed deletion fixture',now());
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
do $$ begin
  begin
    perform public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Attempt to restore deleted account');
    raise exception 'Completed deletion was unexpectedly reactivated';
  exception when others then
    if sqlerrm='Completed deletion was unexpectedly reactivated' then raise; end if;
    if sqlerrm not like '%permanent deletion%' then raise; end if;
  end;
end $$;


reset role;
select set_config('request.jwt.claim.role','service_role',true);
insert into public.account_lifecycle_requests(
 user_id,request_type,status,reason,reviewed_by,reviewed_at,scheduled_for
) values (
 '81000000-0000-0000-0000-000000000001','deletion','approved',
 'Missing refund schema must block deletion','82000000-0000-0000-0000-000000000001',
 now(),now()-interval '31 days'
);
do $missing_refund_schema$ declare v_request uuid; v_claim uuid:=gen_random_uuid(); begin
  select id into v_request from public.account_lifecycle_requests
   where user_id='81000000-0000-0000-0000-000000000001'
     and request_type='deletion' and status='approved'
   order by requested_at desc limit 1;
  if public.claim_account_deletion(v_request,v_claim) is distinct from '81000000-0000-0000-0000-000000000001'::uuid then
    raise exception 'Eligible deletion request could not be claimed for fail-closed test';
  end if;
  begin
    perform public.prepare_account_deletion(v_request,v_claim);
    raise exception 'Deletion unexpectedly proceeded without the refund schema';
  exception when others then
    if sqlerrm='Deletion unexpectedly proceeded without the refund schema' then raise; end if;
    if sqlerrm not like '%Refund schema is unavailable%' then raise; end if;
  end;
  if (select is_active from public.profiles where id='81000000-0000-0000-0000-000000000001') is distinct from true then
    raise exception 'Deletion changed account status before refund schema validation';
  end if;
end $missing_refund_schema$;
insert into auth.users(id,raw_user_meta_data) values
 ('83000000-0000-0000-0000-000000000001','{"display_name":"Deleted Digital Seller"}')
on conflict(id) do nothing;
update public.profiles set role='seller',is_active=false
 where id='83000000-0000-0000-0000-000000000001';
insert into public.account_lifecycle_requests(
 user_id,request_type,status,reason,reviewed_by,reviewed_at,scheduled_for,completed_at
) values (
 '83000000-0000-0000-0000-000000000001','deletion','completed',
 'Seller deletion completed','82000000-0000-0000-0000-000000000001',now(),now()-interval '30 days',now()
);
create table if not exists public.refund_requests (
 id uuid primary key, payment_record_id uuid not null, order_id uuid not null,
 customer_id uuid not null, amount_minor bigint not null, status text not null,
 review_class text not null, customer_reason text not null, created_at timestamptz default now()
);
create table if not exists public.refund_request_items (
 id uuid primary key, refund_request_id uuid not null, order_item_id uuid not null,
 seller_id uuid not null, delivery_type_snapshot text not null,
 eligibility_class text not null, amount_minor bigint not null
);
insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values
 ('84000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000001',
  'Archived refunded ebook','archived-refunded-ebook','A test digital product summary',
  'A test product description','ebooks',1000,'BDT','digital_file','archived'),
 ('84000000-0000-0000-0000-000000000003','83000000-0000-0000-0000-000000000001',
  'Archived unrefunded ebook','archived-unrefunded-ebook','A second test product summary',
  'A second test product description','ebooks',1000,'BDT','digital_file','archived'),
 ('84000000-0000-0000-0000-000000000002','83000000-0000-0000-0000-000000000001',
  'Unused digital file','unused-digital-file','A third test product summary',
  'A third test product description','ebooks',1000,'BDT','digital_file','archived');
insert into public.orders(id,customer_id,status,currency,subtotal_minor,total_minor)
values('85000000-0000-0000-0000-000000000001',
 '81000000-0000-0000-0000-000000000001','completed','BDT',2000,2000);
insert into public.order_items(id,order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor)
values
 ('86000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000001',
  '84000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000001',
  'Archived refunded ebook',1000,1,1000),
 ('86000000-0000-0000-0000-000000000002','85000000-0000-0000-0000-000000000001',
  '84000000-0000-0000-0000-000000000003','83000000-0000-0000-0000-000000000001',
  'Archived unrefunded ebook',1000,1,1000);
insert into public.payment_records(order_id,provider,provider_reference,amount_minor,currency,status)
values('85000000-0000-0000-0000-000000000001','test','account-lifecycle-entitlement',2000,'BDT','partially_refunded');
insert into public.refund_requests(
 id,payment_record_id,order_id,customer_id,amount_minor,status,review_class,customer_reason
) values (
 '87000000-0000-0000-0000-000000000001',
 (select id from public.payment_records where order_id='85000000-0000-0000-0000-000000000001'),
 '85000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000001',
 1000,'completed','standard','Approved item-level partial refund'
);
insert into public.refund_request_items(
 id,refund_request_id,order_item_id,seller_id,delivery_type_snapshot,eligibility_class,amount_minor
) values (
 '88000000-0000-0000-0000-000000000001','87000000-0000-0000-0000-000000000001',
 '86000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000001',
 'digital_file','standard',1000
);
insert into public.product_files(product_id,bucket_id,object_path,original_name,mime_type,byte_size,uploaded_by)
values
 ('84000000-0000-0000-0000-000000000001','takiya-product-files',
  '84000000-0000-0000-0000-000000000001/refunded.pdf','refunded.pdf','application/pdf',100,
  '83000000-0000-0000-0000-000000000001'),
 ('84000000-0000-0000-0000-000000000003','takiya-product-files',
  '84000000-0000-0000-0000-000000000003/unrefunded.pdf','unrefunded.pdf','application/pdf',100,
  '83000000-0000-0000-0000-000000000001'),
 ('84000000-0000-0000-0000-000000000002','takiya-product-files',
  '84000000-0000-0000-0000-000000000002/unused.pdf','unused.pdf','application/pdf',100,
  '83000000-0000-0000-0000-000000000001');
do $$ begin
  if not exists(select 1 from public.account_deletion_product_files_to_remove
    where product_id='84000000-0000-0000-0000-000000000001') then
    raise exception 'Deletion cleanup did not select the fully refunded item file';
  end if;
  if exists(select 1 from public.account_deletion_product_files_to_remove
    where product_id='84000000-0000-0000-0000-000000000003') then
    raise exception 'Deletion cleanup selected a file with an unrefunded buyer entitlement';
  end if;
  if not exists(select 1 from public.account_deletion_product_files_to_remove
    where product_id='84000000-0000-0000-0000-000000000002') then
    raise exception 'Deletion cleanup did not select an unpurchased product file';
  end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
do $$ begin
  if public.can_read_digital_product_file('84000000-0000-0000-0000-000000000001') then
    raise exception 'A refunded item retained digital download access';
  end if;
  if not public.can_read_digital_product_file('84000000-0000-0000-0000-000000000003') then
    raise exception 'A non-refunded item lost digital download access';
  end if;
  begin
    perform * from public.get_entitled_product_file('84000000-0000-0000-0000-000000000001');
    raise exception 'A refunded item retained download file entitlement';
  exception when others then
    if sqlerrm='A refunded item retained download file entitlement' then raise; end if;
    if sqlerrm not like '%No paid entitlement%' then raise; end if;
  end;
  if not exists(select 1 from public.get_entitled_product_file('84000000-0000-0000-0000-000000000003')) then
    raise exception 'A non-refunded item lost download file entitlement';
  end if;
end $$;

reset role;
select set_config('request.jwt.claim.role','service_role',true);
update public.profiles set is_active=false,updated_at=now()
 where id='81000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
do $$ begin
  if public.can_read_digital_product_file('84000000-0000-0000-0000-000000000003') then
    raise exception 'Inactive customer retained storage access';
  end if;
  begin
    perform * from public.get_entitled_product_file('84000000-0000-0000-0000-000000000003');
    raise exception 'Inactive customer retained download entitlement';
  exception when others then
    if sqlerrm='Inactive customer retained download entitlement' then raise; end if;
    if sqlerrm not like '%Active customer account required%' then raise; end if;
  end;
end $$;

reset role;

rollback;
select 'Account lifecycle runtime tests passed' as result;
