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

  if has_function_privilege('anon','public.request_order_refund(uuid,bigint,text)','execute')
     or not has_function_privilege('authenticated','public.request_order_refund(uuid,bigint,text)','execute')
     or has_function_privilege('anon','public.admin_review_order_refund(uuid,text,text)','execute')
     or not has_function_privilege('authenticated','public.admin_review_order_refund(uuid,text,text)','execute')
     or has_function_privilege('anon','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('authenticated','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('service_role','public.admin_complete_order_refund(uuid,text,text,text)','execute') then
    raise exception 'Refund RPC grants do not match the fail-closed release contract';
  end if;

  select pg_get_functiondef('public.admin_complete_order_refund(uuid,text,text,text)'::regprocedure)
    into v_definition;
  if position('Refund completion is disabled until a verified provider execution workflow is independently released' in v_definition)=0 then
    raise exception 'Refund completion RPC is missing the unconditional hard-disable';
  end if;

  select pg_get_functiondef('public.admin_review_order_refund(uuid,text,text)'::regprocedure)
    into v_definition;
  if position('v_payment.order_id<>v_order.id' in v_definition)=0 then
    raise exception 'Refund review RPC does not independently verify payment/order linkage';
  end if;
end $$;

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
    if sqlerrm not like '%Refund completion is disabled until a verified provider execution workflow is independently released%' then
      raise;
    end if;
  end;
end $$;

select 'combined delivery/refund fail-closed runtime checks passed' as result;