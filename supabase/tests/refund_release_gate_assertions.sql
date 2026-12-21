\set ON_ERROR_STOP on
-- Structural release assertions for Main-schema forward-only refund migration 20261221100000.
do $$ begin
 if not exists(select 1 from pg_class where oid='public.refund_requests'::regclass and relrowsecurity)
    or not exists(select 1 from pg_class where oid='public.refund_allocations'::regclass and relrowsecurity)
    or not exists(select 1 from pg_class where oid='public.refund_events'::regclass and relrowsecurity) then
  raise exception 'Refund tables must all have RLS enabled';
 end if;
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='refund_requests'
   and policyname='refund_requests_buyer_admin_read' and cmd='SELECT')
    or not exists(select 1 from pg_policies where schemaname='public' and tablename='refund_events'
   and policyname='refund_events_buyer_admin_read' and cmd='SELECT') then
  raise exception 'Refund owner/admin read isolation policies are missing';
 end if;
 if has_table_privilege('anon','public.refund_requests','SELECT')
    or has_table_privilege('authenticated','public.refund_requests','INSERT')
    or has_table_privilege('authenticated','public.refund_requests','UPDATE')
    or has_table_privilege('authenticated','public.refund_allocations','SELECT')
    or has_table_privilege('authenticated','public.refund_events','INSERT')
    or has_table_privilege('authenticated','public.refund_events','UPDATE')
    or has_table_privilege('authenticated','public.refund_events','DELETE') then
  raise exception 'Refund table ACL is too broad';
 end if;
 if not exists(select 1 from pg_class where oid='public.refund_settlement_confirmations'::regclass and relrowsecurity)
    or has_table_privilege('anon','public.refund_settlement_confirmations','SELECT')
    or has_table_privilege('authenticated','public.refund_settlement_confirmations','INSERT')
    or has_table_privilege('authenticated','public.refund_settlement_confirmations','SELECT') then
  raise exception 'Refund settlement confirmation table must be private and RLS protected';
 end if;
 if has_function_privilege('anon','public.confirm_order_refund_settlement(uuid)','EXECUTE')
    or not has_function_privilege('authenticated','public.confirm_order_refund_settlement(uuid)','EXECUTE') then
  raise exception 'Authenticated second-admin confirmation RPC ACL is incorrect';
 end if;
 if not exists(select 1 from pg_trigger where tgrelid='public.refund_settlement_confirmations'::regclass
   and tgname='refund_settlement_confirmations_immutable' and not tgisinternal)
    or not exists(select 1 from pg_trigger where tgrelid='public.refund_settlement_confirmations'::regclass
   and tgname='refund_settlement_confirmations_no_truncate' and not tgisinternal) then
  raise exception 'Refund settlement confirmation audit must be immutable';
 end if;
 if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='record_verified_order_refund'
   and pg_get_functiondef(p.oid) like '%refund_settlement_confirmations%'
   and pg_get_functiondef(p.oid) like '%p_settled_by%') then
  raise exception 'Trusted settlement must require a persisted authenticated confirmer';
 end if;
 if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='record_verified_order_refund'
   and pg_get_functiondef(p.oid) like '%e.credit_minor>0%'
   and pg_get_functiondef(p.oid) not like '%a.seller_id is not null or a.code=%') then
  raise exception 'Refund allocator must reverse every positive original payment credit component';
 end if;
 if has_function_privilege('anon','public.record_verified_order_refund(uuid,text,text,uuid)','EXECUTE')
    or has_function_privilege('authenticated','public.record_verified_order_refund(uuid,text,text,uuid)','EXECUTE')
    or not has_function_privilege('service_role','public.record_verified_order_refund(uuid,text,text,uuid)','EXECUTE') then
  raise exception 'Trusted refund settlement RPC ACL is incorrect';
 end if;
 if has_function_privilege('anon','public.request_order_refund(uuid,uuid,bigint,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.request_order_refund(uuid,uuid,bigint,text)','EXECUTE') then
  raise exception 'Customer refund request RPC ACL is incorrect';
 end if;
 if not exists(select 1 from information_schema.columns
   where table_schema='public' and table_name='refund_requests' and column_name='order_item_id') then
  raise exception 'Refund requests must be linked to an individual order item';
 end if;
 if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='get_entitled_product_file'
   and pg_get_functiondef(p.oid) like '%rr.order_item_id=oi.id%'
   and pg_get_functiondef(p.oid) like '%rr.status=''settled''%') then
  raise exception 'Product download entitlement must revoke only a settled refunded order item';
 end if;
 if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='can_read_digital_product_file'
   and pg_get_functiondef(p.oid) like '%pr.status in (''verified'',''partially_refunded'')%'
   and pg_get_functiondef(p.oid) like '%rr.order_item_id=oi.id%'
   and pg_get_functiondef(p.oid) like '%rr.status=''settled''%') then
  raise exception 'Private Storage entitlement must preserve non-refunded products after partial refunds';
 end if;
 if not exists(select 1 from pg_trigger where tgrelid='public.refund_requests'::regclass
   and tgname='refund_event_capture' and not tgisinternal)
    or not exists(select 1 from pg_trigger where tgrelid='public.refund_events'::regclass
   and tgname='refund_events_immutable' and not tgisinternal)
    or not exists(select 1 from pg_trigger where tgrelid='public.refund_allocations'::regclass
   and tgname='refund_allocations_immutable' and not tgisinternal) then
  raise exception 'Append-only refund event/allocation triggers are missing';
 end if;
 if not exists(select 1 from pg_indexes where schemaname='public'
   and tablename='refund_requests' and indexdef ilike '%unique%provider_refund_reference%') then
  raise exception 'Unique provider refund reference constraint is missing';
 end if;
 if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='record_verified_order_refund'
   and p.prosecdef and exists(select 1 from unnest(coalesce(p.proconfig,array[]::text[])) s(setting)
     where s.setting='search_path=""')
   and pg_get_functiondef(p.oid) like '%auth.role() is distinct from ''service_role''%'
   and pg_get_functiondef(p.oid) like '%A different finance administrator must confirm refund settlement%') then
  raise exception 'Refund settlement trusted backend or maker-checker guard is missing';
 end if;
end $$;

-- Every public refund RPC/helper must be SECURITY DEFINER with an empty
-- search_path, explicit browser grants, and the trusted settlement boundary.
do $$ declare v_signature text;
begin
  foreach v_signature in array array[
    'public.request_order_refund(uuid,uuid,bigint,text)',
    'public.cancel_order_refund_request(uuid)',
    'public.admin_review_order_refund(uuid,text,text)',
    'public.confirm_order_refund_settlement(uuid)',
    'public.record_verified_order_refund(uuid,text,text,uuid)',
    'public.get_entitled_product_file(uuid)',
    'public.can_read_digital_product_file(text)'
  ] loop
    if not exists(
      select 1 from pg_proc p
      where p.oid=v_signature::regprocedure
        and p.prosecdef
        and exists(select 1 from unnest(coalesce(p.proconfig,array[]::text[])) s(setting)
          where s.setting='search_path=""')
    ) then
      raise exception 'Refund SECURITY DEFINER RPC/helper missing empty search_path: %',v_signature;
    end if;
  end loop;

  if has_function_privilege('anon','public.request_order_refund(uuid,uuid,bigint,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.request_order_refund(uuid,uuid,bigint,text)','EXECUTE')
     or has_function_privilege('anon','public.cancel_order_refund_request(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.cancel_order_refund_request(uuid)','EXECUTE')
     or has_function_privilege('anon','public.admin_review_order_refund(uuid,text,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.admin_review_order_refund(uuid,text,text)','EXECUTE')
     or has_function_privilege('anon','public.confirm_order_refund_settlement(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.confirm_order_refund_settlement(uuid)','EXECUTE')
     or has_function_privilege('anon','public.get_entitled_product_file(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.get_entitled_product_file(uuid)','EXECUTE')
     or has_function_privilege('anon','public.can_read_digital_product_file(text)','EXECUTE')
     or not has_function_privilege('authenticated','public.can_read_digital_product_file(text)','EXECUTE') then
    raise exception 'Authenticated refund/download RPC grants or anonymous denial are incorrect';
  end if;

  if has_function_privilege('anon','public.record_verified_order_refund(uuid,text,text,uuid)','EXECUTE')
     or has_function_privilege('authenticated','public.record_verified_order_refund(uuid,text,text,uuid)','EXECUTE')
     or not has_function_privilege('service_role','public.record_verified_order_refund(uuid,text,text,uuid)','EXECUTE') then
    raise exception 'Provider-confirmed refund settlement must be service-role-only';
  end if;

  if has_function_privilege('anon','public.capture_refund_event()','EXECUTE')
     or has_function_privilege('authenticated','public.capture_refund_event()','EXECUTE')
     or has_function_privilege('anon','public.reject_refund_history_mutation()','EXECUTE')
     or has_function_privilege('authenticated','public.reject_refund_history_mutation()','EXECUTE') then
    raise exception 'Refund trigger functions must not be directly executable by browser roles';
  end if;

  if not exists(select 1 from pg_proc p
    where p.oid='public.admin_review_order_refund(uuid,text,text)'::regprocedure
      and pg_get_functiondef(p.oid) like '%p_decision is null%') then
    raise exception 'Admin refund review must explicitly reject NULL decisions';
  end if;
end $$;
select 'Main-schema refund structural release assertions passed' as result;
