\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data) values
 ('81000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle Customer"}'),
 ('82000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle Admin"}'),
 ('82100000-0000-0000-0000-000000000001','{"display_name":"Second Lifecycle Admin"}')
on conflict(id) do nothing;
select set_config('request.jwt.claim.role','service_role',true);
update public.profiles set role='admin',is_active=true
 where id in ('82000000-0000-0000-0000-000000000001','82100000-0000-0000-0000-000000000001');
-- Keep a second active Admin so the self-deactivation guard is tested independently
-- of the last-active-Admin safeguard.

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
select public.admin_review_account_lifecycle_request(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='reactivation' and status='requested'),
 'approve','Identity and ownership verified'
);
select public.admin_set_account_status('81000000-0000-0000-0000-000000000001',false,'Temporary Admin suspension');
select public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Suspension review completed');
do $$ begin
  begin
    perform public.admin_set_account_status('82000000-0000-0000-0000-000000000001',false,'Try to disable own Admin account');
    raise exception 'Admin unexpectedly deactivated their own account';
  exception when others then
    if sqlerrm='Admin unexpectedly deactivated their own account' then raise; end if;
    if sqlerrm not like '%cannot deactivate their own account%' then raise; end if;
  end;
end $$;
do $$ begin
  if (select is_active from public.profiles where id='82000000-0000-0000-0000-000000000001') is distinct from true then
    raise exception 'Self-deactivation guard changed the invoking Admin account status';
  end if;
end $$;

-- The table's former permissive Admin INSERT branch bypassed RPC-only checks.
-- Even with a second active Admin, direct self-deactivation INSERT must be denied.
do $direct_admin_status_insert$
begin
  begin
    insert into public.account_lifecycle_requests(
      user_id,request_type,status,reason,target_active,reviewed_by,reviewed_at
    ) values (
      auth.uid(),'admin_status_change','requested',
      'Direct table bypass attempt',false,auth.uid(),now()
    );
    raise exception 'Direct Admin status INSERT bypassed RPC-only policy';
  exception
    when insufficient_privilege then
      null;
    when others then
      if sqlerrm='Direct Admin status INSERT bypassed RPC-only policy' then raise; end if;
      raise;
  end;
end
$direct_admin_status_insert$;
do $$ begin
  if (select is_active from public.profiles where id='82000000-0000-0000-0000-000000000001') is distinct from true then
    raise exception 'Direct Admin INSERT changed the invoking Admin account status';
  end if;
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
do $$ begin
  begin
    perform public.prepare_account_deletion(
      (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='approved')
    );
    raise exception 'Deletion worker bypassed the 30-day cooling-off period';
  exception when others then
    if sqlerrm='Deletion worker bypassed the 30-day cooling-off period' then raise; end if;
    if sqlerrm not like '%cooling-off period%' then raise; end if;
  end;
end $$;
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
do $missing_refund_schema$ begin
  begin
    perform public.prepare_account_deletion(
      (select id from public.account_lifecycle_requests
        where user_id='81000000-0000-0000-0000-000000000001'
          and request_type='deletion' and status='approved'
        order by requested_at desc limit 1)
    );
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
  -- This script runs both before and after the fail-closed digital-delivery
  -- migration. Validate buyer entitlement behavior while the RPC is enabled;
  -- after hardening, verify browser execution is revoked instead.
  if has_function_privilege('authenticated','public.get_entitled_product_file(uuid)','EXECUTE') then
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
  else
    -- Expected after fail-closed hardening: browser execution is revoked.
    null;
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
  -- Before the fail-closed migration, the enabled RPC must reject inactive
  -- customers. After that migration, browser roles must not execute it at all.
  if has_function_privilege('authenticated','public.get_entitled_product_file(uuid)','EXECUTE') then
    begin
      perform * from public.get_entitled_product_file('84000000-0000-0000-0000-000000000003');
      raise exception 'Inactive customer retained download entitlement';
    exception when others then
      if sqlerrm='Inactive customer retained download entitlement' then raise; end if;
      if sqlerrm not like '%Active customer account required%' then raise; end if;
    end;
  else
    -- Expected after fail-closed hardening: browser execution is revoked.
    null;
  end if;
end $$;

reset role;

rollback;
select 'Account lifecycle runtime tests passed' as result;
