\set ON_ERROR_STOP on
-- Main-schema adversarial JWT/RLS/RPC checks.
-- Runs after full_schema_payment_earning_runtime.sql on disposable PostgreSQL only.
-- JWT subjects are synthetic test identities, not live Auth accounts.

insert into auth.users(id,raw_user_meta_data) values
 ('21000000-0000-0000-0000-000000000002','{"display_name":"Customer B","role":"admin"}'),
 ('11000000-0000-0000-0000-000000000003','{"display_name":"Inactive Seller"}');

update public.profiles
   set role='seller'::public.account_role,is_active=false
 where id='11000000-0000-0000-0000-000000000003';

-- User-editable raw_user_meta_data must never elevate the database profile role.
do $$ begin
 if (select role from public.profiles where id='21000000-0000-0000-0000-000000000002')<>'customer' then
   raise exception 'user metadata elevated a new profile role';
 end if;
 if has_function_privilege('anon','public.create_order(jsonb)','execute')
    or has_function_privilege('anon','public.get_seller_order_items()','execute')
    or has_function_privilege('anon','public.admin_advance_order(uuid,public.order_status,text)','execute') then
   raise exception 'anon has execute access to an authenticated Marketplace RPC';
 end if;
end $$;

create temporary table customer_b_order(order_id uuid);
grant select,insert on customer_b_order to authenticated;

-- A real authenticated customer JWT can create their own unpaid order through the RPC.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000002',false);
insert into customer_b_order
select public.create_order('[{"product_id":"72000000-0000-0000-0000-000000000001","quantity":1}]'::jsonb);
reset role;

-- Customer A sees only their own profile, orders and order lines; payment rows remain admin-only.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 if (select count(*) from public.profiles)<>1 then
   raise exception 'customer can read another profile';
 end if;
 if (select count(*) from public.orders)<>2 then
   raise exception 'customer can read another customer order or cannot read own orders';
 end if;
 if (select count(*) from public.order_items)<>3 then
   raise exception 'customer order-item RLS does not match owned orders';
 end if;
 if (select count(*) from public.payment_records)<>0 then
   raise exception 'customer can read private payment records';
 end if;
 begin
  update public.profiles set role='admin'::public.account_role
   where id='21000000-0000-0000-0000-000000000001';
  raise exception 'customer changed own role';
 exception when insufficient_privilege then
  null;
 end;
 begin
  perform public.admin_advance_order(
   '71000000-0000-0000-0000-000000000001','processing',null
  );
  raise exception 'customer invoked admin order transition';
 exception when others then
  if sqlerrm='customer invoked admin order transition' then raise; end if;
  if sqlerrm not like '%Admin permission required%' then raise; end if;
 end;
 begin
  if public.cancel_unpaid_order((select order_id from customer_b_order)) then
   raise exception 'Customer A cancelled Customer B unpaid order';
  end if;
  begin
   perform * from public.get_seller_payable_summary();
   raise exception 'customer read seller payable summary';
  exception when others then
   if sqlerrm='customer read seller payable summary' then raise; end if;
   if sqlerrm not like '%Active seller account required%' then raise; end if;
  end;
  perform public.request_seller_payout(1,'customer must not request seller payout');
  raise exception 'customer invoked seller payout request';
 exception when others then
  if sqlerrm='customer invoked seller payout request' then raise; end if;
  if sqlerrm not like '%Active seller account required%' then raise; end if;
 end;
end $$;
reset role;
do $$ begin
 if (select status from public.orders where id=(select order_id from customer_b_order))<>'pending_payment' then
   raise exception 'cross-customer cancellation changed order status';
 end if;
end $$;

-- Customer B may cancel their own unpaid order.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000002',false);
do $$ begin
 if not public.cancel_unpaid_order((select order_id from customer_b_order)) then
   raise exception 'Customer could not cancel own unpaid order';
 end if;
end $$;
reset role;
do $$ begin
 if (select status from public.orders where id=(select order_id from customer_b_order))<>'cancelled' then
   raise exception 'own unpaid order cancellation was not persisted';
 end if;
end $$;

-- Customer B cannot read Customer A's records and sees only their own RPC-created order.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000002',false);
do $$ begin
 if (select count(*) from public.orders)<>1
    or (select count(*) from public.orders where id=(select order_id from customer_b_order))<>1 then
   raise exception 'cross-customer order RLS isolation failed';
 end if;
 if (select count(*) from public.order_items)<>1 then
   raise exception 'cross-customer order-item RLS isolation failed';
 end if;
 if (select count(*) from public.profiles)<>1 then
   raise exception 'customer B can read another customer profile';
 end if;
end $$;
reset role;

-- Sellers see only their own order line projection through the seller RPC.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $$ begin
 if exists (
   select 1 from public.get_seller_order_items()
    where product_id not in (
      '72000000-0000-0000-0000-000000000001',
      '72000000-0000-0000-0000-000000000003'
    )
 ) then raise exception 'Seller A received another seller product line'; end if;
 if (select count(*) from public.get_seller_order_items())<>3 then
   raise exception 'Seller A order projection count is incorrect';
 end if;
 if not exists(select 1 from public.get_seller_payable_summary() where currency='BDT') then
   raise exception 'Active seller cannot read own Seller Payable summary';
 end if;
 begin
  perform public.admin_review_seller_payout(
   '00000000-0000-0000-0000-000000000001','approve',null,null
  );
  raise exception 'Seller invoked admin payout review';
 exception when others then
  if sqlerrm='Seller invoked admin payout review' then raise; end if;
  if sqlerrm not like '%Admin permission required%' then raise; end if;
 end;
 begin
  perform public.create_order('[{"product_id":"72000000-0000-0000-0000-000000000002","quantity":1}]'::jsonb);
  raise exception 'seller created a customer order';
 exception when others then
  if sqlerrm='seller created a customer order' then raise; end if;
  if sqlerrm not like '%Active customer account required%' then raise; end if;
 end;
end $$;
reset role;

-- Inactive seller identities cannot create payout requests or use seller RPCs.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000003',false);
do $$ begin
 begin
  perform * from public.get_seller_payable_summary();
  raise exception 'inactive seller read Seller Payable summary';
 exception when others then
  if sqlerrm='inactive seller read Seller Payable summary' then raise; end if;
  if sqlerrm not like '%Active seller account required%' then raise; end if;
 end;
 begin
  perform public.request_seller_payout(1,'inactive seller attempt');
  raise exception 'inactive seller requested payout';
 exception when others then
  if sqlerrm='inactive seller requested payout' then raise; end if;
  if sqlerrm not like '%Active seller account required%' then raise; end if;
 end;
 begin
  perform * from public.get_seller_order_items();
  raise exception 'inactive seller read seller order projection';
 exception when others then
  if sqlerrm='inactive seller read seller order projection' then raise; end if;
  if sqlerrm not like '%Active seller account required%' then raise; end if;
 end;
end $$;
reset role;

-- Active Admin can inspect all customer orders and payment records.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$ begin
 if (select count(*) from public.orders)<>3 then
   raise exception 'admin cannot inspect all customer orders';
 end if;
 if (select count(*) from public.payment_records)<>1 then
   raise exception 'admin cannot inspect verified payment records';
 end if;
end $$;
reset role;

-- An active Admin can advance a verified paid order and the audit trigger
-- records both transitions with the authenticated actor and supplied note.
-- Roll back the fixture mutations so downstream refund lifecycle tests still
-- receive the original paid order and standard eligibility class.
begin;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $admin_order_transition$
begin
  perform public.admin_advance_order(
    '71000000-0000-0000-0000-000000000001','processing','Admin processing authorization test'
  );
  if (select status from public.orders where id='71000000-0000-0000-0000-000000000001')<>'processing' then
    raise exception 'Active Admin could not advance paid order to processing';
  end if;
  if not exists (
    select 1 from public.order_status_events
     where order_id='71000000-0000-0000-0000-000000000001'
       and new_status='processing'
       and actor_id='22000000-0000-0000-0000-000000000001'
       and note='Admin processing authorization test'
  ) then raise exception 'Admin order transition audit event missing'; end if;

  perform public.admin_advance_order(
    '71000000-0000-0000-0000-000000000001','completed','Admin completion authorization test'
  );
  if (select status from public.orders where id='71000000-0000-0000-0000-000000000001')<>'completed' then
    raise exception 'Active Admin could not advance processing order to completed';
  end if;
end
$admin_order_transition$;
reset role;
rollback;


-- A previously issued Admin JWT must lose its privileges immediately after
-- the authoritative profile role is revoked; JWT claims alone are not authority.
-- Keep this destructive fixture mutation inside a transaction so later tests
-- continue with the original Admin identity and state.
begin;
set session_replication_role = replica;
update public.profiles
   set role='customer'::public.account_role
 where id='22000000-0000-0000-0000-000000000001';
set session_replication_role = origin;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $stale$ begin
 if public.is_admin() then
   raise exception 'stale Admin JWT retained privileges after database role revocation';
 end if;
 begin
  perform public.admin_advance_order(
   '71000000-0000-0000-0000-000000000001','processing','stale admin JWT'
  );
  raise exception 'stale Admin JWT advanced an order after role revocation';
 exception when others then
  if sqlerrm='stale Admin JWT advanced an order after role revocation' then raise; end if;
  if sqlerrm not like '%Admin permission required%' then raise; end if;
 end;
 begin
  perform public.admin_review_seller_payout(
   '00000000-0000-0000-0000-000000000001','approve',null,null
  );
  raise exception 'stale Admin JWT reviewed a payout after role revocation';
 exception when others then
  if sqlerrm='stale Admin JWT reviewed a payout after role revocation' then raise; end if;
  if sqlerrm not like '%Admin permission required%' then raise; end if;
 end;
end $stale$;
reset role;
rollback;

select 'Main-schema adversarial JWT/RLS/RPC runtime checks passed' as result;


-- Seller application RPC: public customers may apply, but cannot approve
-- applications or submit a second pending application for the same account.
create temporary table seller_application_rpc_test(application_id uuid);
grant select,insert on seller_application_rpc_test to authenticated;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000002',false);
insert into seller_application_rpc_test
select public.apply_as_seller(
  'Customer B Legal Name','Customer B Shop',
  'A sufficiently detailed description for seller application testing.',
  '+8801700000002','tin','TIN-TEST-0002'
);
do $seller_apply_owner$
declare v_application uuid;
begin
  select application_id into v_application from seller_application_rpc_test;
  if v_application is null then raise exception 'Seller application RPC did not return an application'; end if;
  if (select count(*) from public.seller_applications where id=v_application)<>1 then
    raise exception 'Applicant cannot read own seller application';
  end if;
  begin
    perform public.apply_as_seller(
      'Customer B Legal Name','Customer B Shop',
      'A second pending application should be rejected.',
      '+8801700000002','tin','TIN-TEST-0002'
    );
    raise exception 'Duplicate pending seller application was accepted';
  exception when others then
    if sqlerrm='Duplicate pending seller application was accepted' then raise; end if;
    if sqlerrm not like '%already pending%' then raise; end if;
  end;
end
$seller_apply_owner$;
reset role;

-- Another customer cannot read or review Customer B's application.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $seller_apply_cross_user$
declare v_application uuid;
begin
  select application_id into v_application from seller_application_rpc_test;
  if exists(select 1 from public.seller_applications where id=v_application) then
    raise exception 'Customer A can read Customer B seller application';
  end if;
  begin
    perform public.review_seller_application(v_application,false,'Unauthorized review attempt');
    raise exception 'Customer reviewed another account seller application';
  exception when others then
    if sqlerrm='Customer reviewed another account seller application' then raise; end if;
    if sqlerrm not like '%Admin permission required%' then raise; end if;
  end;
end
$seller_apply_cross_user$;
reset role;

-- Admin approval succeeds only after the applicant's matching private
-- business-credential evidence is present; verify the role/status audit result.
insert into storage.objects(bucket_id,name)
select 'seller-application-documents',
       '21000000-0000-0000-0000-000000000002/'||application_id::text||'/tin-evidence.pdf'
  from seller_application_rpc_test;
insert into public.seller_application_documents(
  application_id,user_id,document_type,object_path,original_name,mime_type,byte_size
)
select application_id,'21000000-0000-0000-0000-000000000002','tin',
       '21000000-0000-0000-0000-000000000002/'||application_id::text||'/tin-evidence.pdf',
       'tin-evidence.pdf','application/pdf',1024
  from seller_application_rpc_test;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $admin_seller_application_review$
declare v_application uuid;
begin
  select application_id into v_application from seller_application_rpc_test;
  perform public.review_seller_application(v_application,true,'Credential evidence verified');
  if (select status from public.seller_applications where id=v_application)<>'approved' then
    raise exception 'Admin could not approve eligible seller application';
  end if;
  if (select reviewer_id from public.seller_applications where id=v_application)<>'22000000-0000-0000-0000-000000000001' then
    raise exception 'Seller application reviewer attribution missing';
  end if;
  if (select role from public.profiles where id='21000000-0000-0000-0000-000000000002')<>'seller' then
    raise exception 'Approved applicant profile was not promoted to seller';
  end if;
end
$admin_seller_application_review$;
reset role;
