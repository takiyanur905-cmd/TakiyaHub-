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
  if position('Refund completion is disabled until item-level Seller NET reversal, maker-checker, and provider execution are independently released' in v_definition)=0 then
    raise exception 'Refund completion RPC is missing the unconditional hard-disable';
  end if;

  if not exists(select 1 from pg_constraint
       where conname='refund_requests_review_metadata_check'
         and conrelid='public.refund_requests'::regclass)
     or not exists(select 1 from pg_constraint
       where conname='refund_requests_completion_metadata_check'
         and conrelid='public.refund_requests'::regclass) then
    raise exception 'Refund lifecycle attribution constraints are missing';
  end if;

  if not exists(select 1 from pg_indexes
       where schemaname='public'
         and indexname='refund_requests_provider_reference_uq') then
    raise exception 'Global provider refund reference uniqueness guard is missing';
  end if;
  if not exists(select 1 from public.refund_requests where provider_reference='CI-ENTITLEMENT-REFUND-0001')
     or not exists(select 1 from public.refund_requests where status='requested') then
    raise exception 'Provider reference uniqueness fixture rows are missing';
  end if;
  begin
    update public.refund_requests
       set provider_reference='CI-ENTITLEMENT-REFUND-0001'
     where id=(select id from public.refund_requests where status='requested' limit 1);
    raise exception 'Duplicate provider refund reference was accepted';
  exception when unique_violation then
    null;
  end;

  -- A request cannot be promoted to approved without reviewer attribution.
  if not exists(select 1 from public.refund_requests where status='requested') then
    raise exception 'Refund lifecycle constraint fixture request is missing';
  end if;
  begin
    update public.refund_requests
       set status='approved',approved_by=null,reviewed_at=null,review_reason=null
     where id=(select id from public.refund_requests where status='requested' limit 1);
    raise exception 'Refund request accepted an approval state without reviewer attribution';
  exception when check_violation then
    null;
  end;

  -- A request cannot be marked completed without an externally evidenced,
  -- separately attributed completion record.
  begin
    update public.refund_requests
       set status='completed'
     where id=(select id from public.refund_requests where status='requested' limit 1);
    raise exception 'Refund request accepted completion without settlement evidence';
  exception when check_violation then
    null;
  end;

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

-- ACLs above intentionally deny every application role, including authenticated
-- admins. Invoke as the migration/test owner while preserving an authenticated
-- admin JWT claim to exercise the function's unconditional internal hard-disable.
reset role;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$
begin
  begin
    perform public.admin_complete_order_refund(
      '00000000-0000-0000-0000-000000000001',null,null,null
    );
    raise exception 'Refund completion unexpectedly succeeded while disabled';
  exception when others then
    if sqlerrm='Refund completion unexpectedly succeeded while disabled' then raise; end if;
    if sqlerrm not like '%Refund completion is disabled until item-level Seller NET reversal, maker-checker, and provider execution are independently released%' then
      raise;
    end if;
  end;
end $$;

select 'combined delivery/refund fail-closed runtime checks passed' as result;