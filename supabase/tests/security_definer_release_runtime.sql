\set ON_ERROR_STOP on
-- Production SECURITY DEFINER warning triage. These 17 RPCs are intentional
-- authenticated endpoints; each must be owner-controlled, search_path-locked,
-- non-public/non-anonymous, and internally authenticated/role-scoped.
do $security_release$
declare
  expected record;
  actual_count integer;
begin
  select count(*) into actual_count
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.prosecdef
     and p.proname in (
      'admin_advance_order','admin_review_account_lifecycle_request',
      'admin_review_order_refund','admin_review_seller_payout','apply_as_seller',
      'cancel_account_deletion','cancel_seller_payout_request','cancel_unpaid_order',
      'create_order','get_seller_order_items','get_seller_payable_summary',
      'is_admin','request_order_refund_items','request_seller_payout',
      'review_product_listing','review_seller_application','seller_record_service_event'
     );
  if actual_count<>17 then
    raise exception 'Expected 17 reviewed authenticated SECURITY DEFINER RPCs; found %',actual_count;
  end if;

  for expected in
    select p.oid::regprocedure as signature,p.proowner,p.proconfig,
           pg_get_functiondef(p.oid) as definition,
           has_function_privilege('anon',p.oid,'EXECUTE') as anon_exec,
           has_function_privilege('authenticated',p.oid,'EXECUTE') as auth_exec,
           has_function_privilege('service_role',p.oid,'EXECUTE') as service_exec,
           exists(select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
             where a.grantee=0 and a.privilege_type='EXECUTE') as public_exec
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public' and p.prosecdef
       and p.proname in (
        'admin_advance_order','admin_review_account_lifecycle_request',
        'admin_review_order_refund','admin_review_seller_payout','apply_as_seller',
        'cancel_account_deletion','cancel_seller_payout_request','cancel_unpaid_order',
        'create_order','get_seller_order_items','get_seller_payable_summary',
        'is_admin','request_order_refund_items','request_seller_payout',
        'review_product_listing','review_seller_application','seller_record_service_event'
       )
  loop
    if expected.proowner<>(select oid from pg_roles where rolname='postgres')
       or not ('search_path=""'=any(coalesce(expected.proconfig,'{}'::text[])))
       or expected.anon_exec or expected.public_exec
       or not expected.auth_exec or expected.service_exec
       or (position('auth.uid()' in expected.definition)=0
           and position('is_admin()' in expected.definition)=0) then
      raise exception 'SECURITY DEFINER endpoint failed release contract: %, anon=%, auth=%, service=%, public=%, config=%',
        expected.signature,expected.anon_exec,expected.auth_exec,expected.service_exec,expected.public_exec,expected.proconfig;
    end if;
  end loop;

  -- Server-only worker claims intentionally have no client policy. No client
  -- table privilege is granted, while the trusted worker role retains access.
  if not (select relrowsecurity from pg_class where oid='public.account_deletion_worker_claims'::regclass)
     or has_table_privilege('anon','public.account_deletion_worker_claims','select,insert,update,delete')
     or has_table_privilege('authenticated','public.account_deletion_worker_claims','select,insert,update,delete')
     or not has_table_privilege('service_role','public.account_deletion_worker_claims','select,insert,update,delete')
     or not exists(select 1 from pg_policies
       where schemaname='public' and tablename='account_deletion_worker_claims'
         and policyname='account_deletion_worker_claims_deny_client_roles') then
    raise exception 'Account-deletion worker table is not isolated to the trusted backend';
  end if;

  if has_function_privilege('anon','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('authenticated','public.admin_complete_order_refund(uuid,text,text,text)','execute')
     or has_function_privilege('service_role','public.admin_complete_order_refund(uuid,text,text,text)','execute') then
    raise exception 'Refund completion is exposed before its separate release gate';
  end if;
end
$security_release$;
select '17 authenticated SECURITY DEFINER RPC boundaries and server-only worker isolation passed' as result;
