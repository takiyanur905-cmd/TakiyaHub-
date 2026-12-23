\set ON_ERROR_STOP on
-- Combined delivery/refund draft release assertions.
-- Disposable PostgreSQL CI only; never run against a hosted project.

do $$
declare
  v_definition text;
begin
  if to_regclass('public.service_delivery_events') is null
     or to_regclass('public.digital_access_grants') is null
     or to_regclass('public.refund_requests') is null
     or to_regclass('public.refund_events') is null
     or to_regclass('public.refund_seller_adjustments') is null then
    raise exception 'Combined draft did not create every required evidence/refund table';
  end if;

  if has_table_privilege('anon','public.refund_requests','select')
     or has_table_privilege('anon','public.refund_requests','insert')
     or has_table_privilege('authenticated','public.refund_requests','insert')
     or has_table_privilege('authenticated','public.refund_requests','update')
     or has_table_privilege('authenticated','public.refund_requests','delete')
     or has_table_privilege('anon','public.digital_access_grants','select')
     or has_table_privilege('authenticated','public.digital_access_grants','insert')
     or has_table_privilege('authenticated','public.digital_access_grants','update')
     or has_table_privilege('authenticated','public.digital_access_grants','delete')
     or has_table_privilege('authenticated','public.service_delivery_events','insert')
     or has_table_privilege('authenticated','public.service_delivery_events','update')
     or has_table_privilege('authenticated','public.service_delivery_events','delete') then
    raise exception 'Combined evidence/refund tables expose unauthorized direct client access';
  end if;

  if has_function_privilege('anon','public.calculate_refund_item_seller_net_deltas(uuid)','execute')
     or has_function_privilege('authenticated','public.calculate_refund_item_seller_net_deltas(uuid)','execute')
     or has_function_privilege('service_role','public.calculate_refund_item_seller_net_deltas(uuid)','execute')
     or has_function_privilege('anon','public.request_order_refund(uuid,bigint,text)','execute')
     or has_function_privilege('authenticated','public.request_order_refund(uuid,bigint,text)','execute')
     or has_function_privilege('anon','public.request_order_refund_items(uuid,jsonb,text)','execute')
     or not has_function_privilege('authenticated','public.request_order_refund_items(uuid,jsonb,text)','execute')
     or has_function_privilege('anon','public.admin_review_order_refund(uuid,text,text)','execute')
     or not has_function_privilege('authenticated','public.admin_review_order_refund(uuid,text,text)','execute')
     or has_function_privilege('anon','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('authenticated','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('service_role','public.admin_complete_order_refund(uuid,text,text,text)','execute') then
    raise exception 'Refund RPC grants do not match the fail-closed release contract';
  end if;

  select pg_get_functiondef('public.admin_complete_order_refund(uuid,text,text,text)'::regprocedure)
    into v_definition;
  if position('calculate_refund_item_seller_net_deltas' in v_definition)=0
     or position('a different finance administrator' in v_definition)=0
     or position('ledger_transaction_is_balanced' in v_definition)=0
     or position('order_refund' in v_definition)=0 then
    raise exception 'Item-level completion RPC lacks seller-specific balanced-ledger and maker-checker controls';
  end if;

  select pg_get_functiondef('public.admin_review_order_refund(uuid,text,text)'::regprocedure)
    into v_definition;
  if position('v_payment.order_id<>v_order.id' in v_definition)=0 then
    raise exception 'Refund review RPC does not independently verify payment/order linkage';
  end if;

  select pg_get_functiondef('public.request_order_refund_items(uuid,jsonb,text)'::regprocedure)
    into v_definition;
  if position('Asia/Dhaka' in v_definition)=0
     or position('interval ''7 days''' in v_definition)=0 then
    raise exception 'Refund request does not use the explicit Dhaka-local seven-day deadline';
  end if;

  select pg_get_functiondef('public.admin_review_order_refund(uuid,text,text)'::regprocedure)
    into v_definition;
  if position('Asia/Dhaka' in v_definition)=0
     or position('interval ''7 days''' in v_definition)=0 then
    raise exception 'Refund review does not recheck the Dhaka-local seven-day deadline';
  end if;

end $$;


-- Explicit timezone contract: same local wall-clock time seven calendar days
-- after order creation in Asia/Dhaka; the exact deadline is inclusive.
do $dhaka_deadline$
declare
  v_created timestamptz := '2026-12-20 23:30:00+06'::timestamptz;
  v_deadline timestamp without time zone;
begin
  set timezone='UTC';
  v_deadline := (v_created at time zone 'Asia/Dhaka') + interval '7 days';
  if v_deadline <> timestamp '2026-12-27 23:30:00' then
    raise exception 'Dhaka-local seven-day deadline was calculated incorrectly';
  end if;
  if timestamp '2026-12-27 23:30:00' > v_deadline then
    raise exception 'Exact seven-day deadline must remain inclusive';
  end if;
  if timestamp '2026-12-27 23:30:00.000001' <= v_deadline then
    raise exception 'Time immediately after the deadline must be expired';
  end if;
  set timezone='America/Los_Angeles';
  if ((v_created at time zone 'Asia/Dhaka') + interval '7 days') <> v_deadline then
    raise exception 'Deadline calculation changed with database session timezone';
  end if;
end $dhaka_deadline$;

-- Completion is implemented for controlled owner-level testing only. All API roles,
-- including authenticated admins and service_role, remain denied EXECUTE until
-- an independent release decision and provider/backup gates are complete.
do $$
begin
  if has_function_privilege('anon','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('authenticated','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('service_role','public.admin_complete_order_refund(uuid,text,text,text)','execute') then
    raise exception 'Refund completion RPC must remain unavailable to API roles';
  end if;
end $$;

select 'combined delivery/refund release-boundary runtime checks passed' as result;
