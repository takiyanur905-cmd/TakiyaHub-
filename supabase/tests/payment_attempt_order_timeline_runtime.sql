\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Requires canonical schema and
-- full_schema_payment_earning_runtime.sql fixtures plus the payment attempt draft.

create temporary table payment_attempt_test_ids(kind text primary key,id uuid);
grant select,insert on payment_attempt_test_ids to service_role;
grant select on payment_attempt_test_ids to authenticated;

-- Customer checkout retries reuse one idempotency key and cannot create
-- duplicate orders; changed cart contents require a new key.
create temporary table order_idempotency_test(first_id uuid,second_id uuid);
grant select,insert on order_idempotency_test to authenticated;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
insert into order_idempotency_test
select
 public.create_order_idempotent(
  jsonb_build_array(jsonb_build_object('product_id','72000000-0000-0000-0000-000000000003','quantity',1)),
  'order-create-idempotency-0001'
 ),
 public.create_order_idempotent(
  jsonb_build_array(jsonb_build_object('product_id','72000000-0000-0000-0000-000000000003','quantity',1)),
  'order-create-idempotency-0001'
 );
do $$ declare v_order uuid;
begin
 select first_id into v_order from order_idempotency_test;
 if v_order is null or (select second_id from order_idempotency_test)<>v_order then
   raise exception 'checkout retry did not return the original order';
 end if;
 if (select count(*) from public.orders where id=v_order)<>1
    or (select count(*) from public.order_items where order_id=v_order)<>1 then
   raise exception 'checkout retry created duplicate order rows or line items';
 end if;
 begin
  perform public.create_order_idempotent(
   jsonb_build_array(jsonb_build_object('product_id','72000000-0000-0000-0000-000000000003','quantity',2)),
   'order-create-idempotency-0001'
  );
  raise exception 'changed cart payload reused an idempotency key';
 exception when others then
  if sqlerrm='changed cart payload reused an idempotency key' then raise; end if;
  if sqlerrm not like '%payload mismatch%' then raise; end if;
 end;
end $$;
reset role;

-- A browser cannot read payment attempts/events or call trusted payment RPCs.
do $$ begin
 if has_table_privilege('anon','public.order_creation_requests','select')
    or has_table_privilege('authenticated','public.order_creation_requests','select')
    or has_table_privilege('anon','public.payment_attempts','select')
    or has_table_privilege('authenticated','public.payment_attempts','select')
    or has_table_privilege('anon','public.payment_provider_events','select')
    or has_table_privilege('authenticated','public.payment_provider_events','select') then
   raise exception 'browser roles can read private payment attempt/event records';
 end if;
 if has_function_privilege('anon','public.create_order_idempotent(jsonb,text)','execute')
    or has_function_privilege('service_role','public.create_order_idempotent(jsonb,text)','execute')
    or not has_function_privilege('authenticated','public.create_order_idempotent(jsonb,text)','execute')
    or has_function_privilege('anon','public.create_payment_attempt(uuid,uuid,text,text)','execute')
    or has_function_privilege('authenticated','public.create_payment_attempt(uuid,uuid,text,text)','execute')
    or has_function_privilege('authenticated','public.record_payment_attempt_checkout(uuid,text,timestamptz)','execute')
    or has_function_privilege('authenticated','public.record_payment_provider_event(text,text,uuid,text,text,boolean,boolean,text,bigint,text)','execute')
    or has_function_privilege('anon','public.get_my_order_timeline(uuid)','execute')
    or has_function_privilege('service_role','public.get_my_order_timeline(uuid)','execute')
    or has_function_privilege('anon','public.get_admin_payment_reconciliation_queue()','execute')
    or has_function_privilege('service_role','public.get_admin_payment_reconciliation_queue()','execute')
    or has_function_privilege('anon','public.admin_resolve_payment_attempt_reconciliation(uuid,text,text,text)','execute')
    or has_function_privilege('service_role','public.admin_resolve_payment_attempt_reconciliation(uuid,text,text,text)','execute') then
   raise exception 'payment/timeline RPC grants are broader than intended';
 end if;
 if not has_function_privilege('service_role','public.create_payment_attempt(uuid,uuid,text,text)','execute')
    or not has_function_privilege('service_role','public.record_payment_provider_event(text,text,uuid,text,text,boolean,boolean,text,bigint,text)','execute')
    or not has_function_privilege('authenticated','public.get_my_order_timeline(uuid)','execute') then
   raise exception 'expected trusted payment or customer timeline RPC grant is missing';
 end if;
end $$;

-- Create one attempt for the second pending order. Exact idempotent retry
-- returns the same attempt and never creates a second active checkout.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into payment_attempt_test_ids
select 'success',public.create_payment_attempt(
 '71000000-0000-0000-0000-000000000002',
 '21000000-0000-0000-0000-000000000001',
 'test-provider','idempotency-success-0001'
);
do $$ declare v_retry uuid; v_original uuid;
begin
 select id into v_original from payment_attempt_test_ids where kind='success';
 v_retry:=public.create_payment_attempt(
  '71000000-0000-0000-0000-000000000002',
  '21000000-0000-0000-0000-000000000001',
  'test-provider','idempotency-success-0001'
 );
 if v_retry<>v_original then raise exception 'idempotent checkout retry created a new attempt'; end if;
end $$;

-- Reusing the same idempotency key for a different order/customer is rejected.
do $$ begin
 begin
  perform public.create_payment_attempt(
   '71000000-0000-0000-0000-000000000001',
   '21000000-0000-0000-0000-000000000001',
   'test-provider','idempotency-success-0001'
  );
  raise exception 'cross-order idempotency key reuse unexpectedly succeeded';
 exception when others then
  if sqlerrm='cross-order idempotency key reuse unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%already bound to another order%' then raise; end if;
 end;
end $$;

select public.record_payment_attempt_checkout(
 (select id from payment_attempt_test_ids where kind='success'),
 'CHECKOUT-SESSION-0001',now()+interval '15 minutes'
);

-- A provider webhook without a verified signature must be rejected before any
-- event or financial record is created.
do $$ begin
 begin
  perform public.record_payment_provider_event(
   'test-provider','EVENT-UNSIGNED-0001',
   (select id from payment_attempt_test_ids where kind='success'),
   'payment.succeeded',repeat('a',64),false,true,
   'PAYMENT-UNSIGNED-0001',5000,'BDT'
  );
  raise exception 'unsigned provider event unexpectedly accepted';
 exception when others then
  if sqlerrm='unsigned provider event unexpectedly accepted' then raise; end if;
  if sqlerrm not like '%signature verification required%' then raise; end if;
 end;
end $$;

-- One verified success posts one payment and one balanced journal. A duplicate
-- provider event ID is idempotently ignored.
create temporary table payment_event_result(first_result boolean,duplicate_result boolean);
grant select,insert on payment_event_result to service_role;
insert into payment_event_result
select
 public.record_payment_provider_event(
  'test-provider','EVENT-SUCCESS-0001',
  (select id from payment_attempt_test_ids where kind='success'),
  'payment.succeeded',repeat('b',64),true,true,
  'PAYMENT-ATTEMPT-SUCCESS-0001',5000,'BDT'
 ),
 public.record_payment_provider_event(
  'test-provider','EVENT-SUCCESS-0001',
  (select id from payment_attempt_test_ids where kind='success'),
  'payment.succeeded',repeat('b',64),true,true,
  'PAYMENT-ATTEMPT-SUCCESS-0001',5000,'BDT'
 );
reset role;

do $$ declare v_order_tx uuid; v_attempt_status text;
begin
 if (select first_result from payment_event_result) is distinct from true
    or (select duplicate_result from payment_event_result) is distinct from false then
   raise exception 'provider event processing/idempotency result is incorrect';
 end if;
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000002')<>'paid' then
   raise exception 'verified provider success did not mark the order paid';
 end if;
 select status into v_attempt_status from public.payment_attempts
  where id=(select id from payment_attempt_test_ids where kind='success');
 if v_attempt_status<>'succeeded' then raise exception 'payment attempt did not reach succeeded'; end if;
 if (select count(*) from public.payment_records
      where order_id='71000000-0000-0000-0000-000000000002')<>1 then
   raise exception 'provider event created duplicate payment records';
 end if;
 select id into v_order_tx from public.ledger_transactions
  where reference_type='order_payment'
    and reference_id='71000000-0000-0000-0000-000000000002';
 if v_order_tx is null or not public.ledger_transaction_is_balanced(v_order_tx) then
   raise exception 'verified provider event did not create one balanced payment journal';
 end if;
 if (select count(*) from public.payment_provider_events
      where provider='test-provider' and provider_event_id='EVENT-SUCCESS-0001')<>1 then
   raise exception 'provider event idempotency constraint failed';
 end if;
end $$;

-- Build a second pending order for a provider-declared failure.
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('71000000-0000-0000-0000-000000000003',
 '21000000-0000-0000-0000-000000000001','pending_payment','BDT',5000,0,5000);
insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot)
values('71000000-0000-0000-0000-000000000003',
 '72000000-0000-0000-0000-000000000003',
 '11000000-0000-0000-0000-000000000001','Failed attempt item',5000,1,5000,'service');

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into payment_attempt_test_ids
select 'failed',public.create_payment_attempt(
 '71000000-0000-0000-0000-000000000003',
 '21000000-0000-0000-0000-000000000001',
 'test-provider','idempotency-failed-0001'
);
select public.record_payment_attempt_checkout(
 (select id from payment_attempt_test_ids where kind='failed'),
 'CHECKOUT-SESSION-FAILED-0001',now()+interval '15 minutes'
);
select public.record_payment_provider_event(
 'test-provider','EVENT-FAILED-0001',
 (select id from payment_attempt_test_ids where kind='failed'),
 'payment.failed',repeat('c',64),true,false,null,null,null
);
reset role;

do $$ begin
 if (select status from public.payment_attempts
      where id=(select id from payment_attempt_test_ids where kind='failed'))<>'failed' then
   raise exception 'provider failure did not fail the payment attempt';
 end if;
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000003')<>'pending_payment'
    or exists(select 1 from public.payment_records where order_id='71000000-0000-0000-0000-000000000003')
    or exists(select 1 from public.ledger_transactions where reference_type='order_payment' and reference_id='71000000-0000-0000-0000-000000000003') then
   raise exception 'failed payment changed order or financial ledger';
 end if;
end $$;

-- Build a third order; cancellation races are serialized order -> attempt.
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('71000000-0000-0000-0000-000000000004',
 '21000000-0000-0000-0000-000000000001','pending_payment','BDT',5000,0,5000);
insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot)
values('71000000-0000-0000-0000-000000000004',
 '72000000-0000-0000-0000-000000000003',
 '11000000-0000-0000-0000-000000000001','Cancelled order item',5000,1,5000,'service');

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into payment_attempt_test_ids
select 'cancelled',public.create_payment_attempt(
 '71000000-0000-0000-0000-000000000004',
 '21000000-0000-0000-0000-000000000001',
 'test-provider','idempotency-cancelled-0001'
);
select public.record_payment_attempt_checkout(
 (select id from payment_attempt_test_ids where kind='cancelled'),
 'CHECKOUT-SESSION-CANCELLED-0001',now()+interval '15 minutes'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
select public.cancel_unpaid_order('71000000-0000-0000-0000-000000000004');
reset role;

-- Late success after customer cancellation is retained as a reconciliation
-- exception, never resurrects the cancelled order or posts a payment.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_payment_provider_event(
 'test-provider','EVENT-LATE-SUCCESS-0001',
 (select id from payment_attempt_test_ids where kind='cancelled'),
 'payment.succeeded',repeat('d',64),true,true,
 'PAYMENT-LATE-SUCCESS-0001',5000,'BDT'
);
reset role;

do $$ begin
 if (select status from public.orders where id='71000000-0000-0000-0000-000000000004')<>'cancelled'
    or (select status from public.payment_attempts
      where id=(select id from payment_attempt_test_ids where kind='cancelled'))<>'reconciliation_required'
    or (select processing_status from public.payment_provider_events
      where provider_event_id='EVENT-LATE-SUCCESS-0001')<>'rejected'
    or exists(select 1 from public.payment_records where order_id='71000000-0000-0000-0000-000000000004') then
   raise exception 'late provider success silently revived a cancelled order';
 end if;
end $$;

-- Admin-only reconciliation: an externally refunded late success can be
-- cleared only with a distinct evidence reference and an audited Admin actor.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$ declare v_count integer;
begin
  select count(*) into v_count from public.get_admin_payment_reconciliation_queue()
   where payment_attempt_id=(select id from payment_attempt_test_ids where kind='cancelled');
  if v_count<>1 then raise exception 'Admin reconciliation queue omitted late-success attempt'; end if;
  perform public.admin_resolve_payment_attempt_reconciliation(
    (select id from payment_attempt_test_ids where kind='cancelled'),
    'externally_refunded','Provider confirmed external refund',
    'evidence:external-refund-0001'
  );
end $$;
reset role;

do $$ begin
 if (select status from public.payment_attempts
      where id=(select id from payment_attempt_test_ids where kind='cancelled'))<>'cancelled'
    or (select status from public.orders where id='71000000-0000-0000-0000-000000000004')<>'cancelled'
    or not exists(select 1 from public.payment_attempt_reconciliation_events
      where payment_attempt_id=(select id from payment_attempt_test_ids where kind='cancelled')
        and actor_id='22000000-0000-0000-0000-000000000001'
        and resolution='externally_refunded'
        and evidence_reference='evidence:external-refund-0001') then
   raise exception 'Admin reconciliation resolution was not safely audited';
 end if;
end $$;

-- A second late/mismatched event can be cleared as not captured while the
-- order remains pending, permitting a new idempotent checkout attempt.
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('71000000-0000-0000-0000-000000000005',
 '21000000-0000-0000-0000-000000000001','pending_payment','BDT',5000,0,5000);
insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot)
values('71000000-0000-0000-0000-000000000005',
 '72000000-0000-0000-0000-000000000003',
 '11000000-0000-0000-0000-000000000001','Mismatch payment item',5000,1,5000,'service');
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
insert into payment_attempt_test_ids
select 'mismatch',public.create_payment_attempt(
 '71000000-0000-0000-0000-000000000005',
 '21000000-0000-0000-0000-000000000001',
 'test-provider','idempotency-mismatch-0001'
);
select public.record_payment_attempt_checkout(
 (select id from payment_attempt_test_ids where kind='mismatch'),
 'CHECKOUT-SESSION-MISMATCH-0001',now()+interval '15 minutes'
);
select public.record_payment_provider_event(
 'test-provider','EVENT-MISMATCH-0001',
 (select id from payment_attempt_test_ids where kind='mismatch'),
 'payment.succeeded',repeat('e',64),true,true,
 'PAYMENT-MISMATCH-0001',4999,'BDT'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_resolve_payment_attempt_reconciliation(
 (select id from payment_attempt_test_ids where kind='mismatch'),
 'not_captured','Provider dashboard confirms no captured funds',null
);
reset role;

do $$ begin
 if (select status from public.payment_attempts
      where id=(select id from payment_attempt_test_ids where kind='mismatch'))<>'failed'
    or (select status from public.orders where id='71000000-0000-0000-0000-000000000005')<>'pending_payment'
    or not exists(select 1 from public.payment_attempt_reconciliation_events
      where payment_attempt_id=(select id from payment_attempt_test_ids where kind='mismatch')
        and actor_id='22000000-0000-0000-0000-000000000002'
        and resolution='not_captured') then
   raise exception 'not-captured reconciliation did not preserve the pending order and audit actor';
 end if;
end $$;

-- A separate active customer is used to prove cross-customer isolation.
insert into auth.users(id,raw_user_meta_data)
values('21000000-0000-0000-0000-000000000009','{"display_name":"Other Timeline Customer"}');
update public.profiles set role='customer'::public.account_role,is_active=true
 where id='21000000-0000-0000-0000-000000000009';

-- Customer timeline exposes only the authenticated customer's own order events.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $$ begin
 if not exists(select 1 from public.get_my_order_timeline('71000000-0000-0000-0000-000000000002')
   where new_status='paid') then
   raise exception 'customer order timeline omitted the verified paid transition';
 end if;
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000009',false);
do $$ begin
 if exists(select 1 from public.get_my_order_timeline('71000000-0000-0000-0000-000000000002')) then
   raise exception 'another account can read a different customer's order timeline';
 end if;
end $$;
reset role;

select 'payment attempt, webhook idempotency, late-success and order timeline checks passed' as result;
