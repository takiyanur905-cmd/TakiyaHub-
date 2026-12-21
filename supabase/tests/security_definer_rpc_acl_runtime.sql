\set ON_ERROR_STOP on
-- Regression gate for the 15 authenticated-callable SECURITY DEFINER RPCs.
-- Disposable PostgreSQL only. Verifies intended API exposure and hardened
-- function settings; role-specific authorization behavior is tested separately
-- by main_schema_core_rls_rpc_runtime.sql.

do $rpc_acl$
declare
  expected_names text[] := array[
    'admin_advance_order',
    'admin_review_seller_payout',
    'apply_as_seller',
    'can_read_digital_product_file',
    'cancel_seller_payout_request',
    'cancel_unpaid_order',
    'create_order',
    'get_entitled_product_file',
    'get_seller_order_items',
    'get_seller_payable_summary',
    'is_admin',
    'request_seller_payout',
    'review_product_listing',
    'review_seller_application',
    'seller_record_service_event'
  ];
  actual_count integer;
  bad record;
begin
  select count(*) into actual_count
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public'
     and p.proname = any(expected_names)
     and p.prosecdef;

  if actual_count <> cardinality(expected_names) then
    raise exception 'Expected % SECURITY DEFINER RPCs, found %',
      cardinality(expected_names), actual_count;
  end if;

  for bad in
    select p.oid::regprocedure as signature,
           p.prosecdef,
           p.proconfig,
           exists (select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a where a.grantee=0 and a.privilege_type='EXECUTE') as public_exec,
           has_function_privilege('anon',p.oid,'EXECUTE') as anon_exec,
           has_function_privilege('authenticated',p.oid,'EXECUTE') as auth_exec
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and p.proname = any(expected_names)
       and (
         not p.prosecdef
         or p.proconfig is null
         or not ('search_path=""' = any(p.proconfig))
         or exists (select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a where a.grantee=0 and a.privilege_type='EXECUTE')
         or has_function_privilege('anon',p.oid,'EXECUTE')
         or not has_function_privilege('authenticated',p.oid,'EXECUTE')
       )
  loop
    raise exception 'SECURITY DEFINER RPC ACL/config regression: %, definer=%, settings=%, PUBLIC=%, anon=%, authenticated=%',
      bad.signature,bad.prosecdef,bad.proconfig,bad.public_exec,bad.anon_exec,bad.auth_exec;
  end loop;
end
$rpc_acl$;

-- Also inventory EVERY public SECURITY DEFINER function, not only the
-- expected browser RPC names. This prevents a newly added helper/trigger
-- function from silently inheriting PUBLIC, anon, or authenticated access.
do $all_definer_acl$
declare
  expected_browser_names text[] := array[
    'admin_advance_order','admin_review_seller_payout','apply_as_seller',
    'can_read_digital_product_file','cancel_seller_payout_request',
    'cancel_unpaid_order','create_order','get_entitled_product_file',
    'get_seller_order_items','get_seller_payable_summary','is_admin',
    'request_seller_payout','review_product_listing','review_seller_application',
    'seller_record_service_event'
  ];
  bad record;
begin
  for bad in
    select p.oid::regprocedure as signature,
           p.proname,
           p.proconfig,
           exists (
             select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
              where a.grantee=0 and a.privilege_type='EXECUTE'
           ) as public_exec,
           has_function_privilege('anon',p.oid,'EXECUTE') as anon_exec,
           has_function_privilege('authenticated',p.oid,'EXECUTE') as auth_exec,
           has_function_privilege('service_role',p.oid,'EXECUTE') as service_exec
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public' and p.prosecdef
       and (
         p.proconfig is null
         or not ('search_path=""' = any(p.proconfig))
         or exists (
           select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
            where a.grantee=0 and a.privilege_type='EXECUTE'
         )
         or has_function_privilege('anon',p.oid,'EXECUTE')
         or (has_function_privilege('authenticated',p.oid,'EXECUTE')
             and not (p.proname=any(expected_browser_names)))
         or (p.proname=any(array['record_verified_order_payment','record_digital_access_grant'])
             and not has_function_privilege('service_role',p.oid,'EXECUTE'))
         or (p.proname<>all(array['record_verified_order_payment','record_digital_access_grant'])
             and has_function_privilege('service_role',p.oid,'EXECUTE'))
       )
  loop
    raise exception 'Unexpected public SECURITY DEFINER exposure: %, PUBLIC=%, anon=%, authenticated=%, service_role=%, settings=%',
      bad.signature,bad.public_exec,bad.anon_exec,bad.auth_exec,bad.service_exec,bad.proconfig;
  end loop;
end
$all_definer_acl$;

select 'SECURITY DEFINER RPC ACL and search_path regression checks passed' as result;
