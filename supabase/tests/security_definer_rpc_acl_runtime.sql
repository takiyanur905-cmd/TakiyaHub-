\set ON_ERROR_STOP on
-- Regression gate for authenticated-callable SECURITY DEFINER RPCs and explicitly allowlisted backend-only helpers.
-- Includes all explicitly authorized browser RPCs and separately allowlisted backend/service helpers; revoked entitlement helpers remain restricted.
-- Disposable PostgreSQL only. Verifies intended API exposure and hardened
-- function settings; role-specific authorization behavior is tested separately
-- by main_schema_core_rls_rpc_runtime.sql.

do $rpc_acl$
declare
  expected_signatures regprocedure[] := array[
    to_regprocedure('public.can_read_digital_product_file(text,text)'),
    to_regprocedure('public.request_order_refund_items(uuid,jsonb,text)'),
    to_regprocedure('public.get_entitled_product_file(uuid)'),
    to_regprocedure('public.admin_advance_order(uuid,public.order_status,text)'),
    to_regprocedure('public.admin_review_order_refund(uuid,text,text)'),
    to_regprocedure('public.admin_review_account_lifecycle_request(uuid,text,text)'),
    to_regprocedure('public.admin_set_account_status(uuid,boolean,text)'),
    to_regprocedure('public.admin_review_seller_payout(uuid,text,text,text)'),
    to_regprocedure('public.apply_as_seller(text,text,text,text,text,text)'),
    to_regprocedure('public.cancel_account_deletion(uuid)'),
    to_regprocedure('public.cancel_seller_payout_request(uuid)'),
    to_regprocedure('public.cancel_unpaid_order(uuid)'),
    to_regprocedure('public.create_order(jsonb)'),
    to_regprocedure('public.get_seller_order_items()'),
    to_regprocedure('public.get_seller_payable_summary()'),
    to_regprocedure('public.is_admin()'),
    to_regprocedure('public.request_seller_payout(bigint,text)'),
    to_regprocedure('public.review_product_listing(uuid,boolean,text)'),
    to_regprocedure('public.review_seller_application(uuid,boolean,text)'),
    to_regprocedure('public.seller_record_service_event(uuid,text,text,text)'),
    to_regprocedure('public.submit_business_lead(uuid,text,text,text,text,text)'),
    to_regprocedure('public.review_phase3_listing(text,uuid,boolean,text)'),
    to_regprocedure('public.submit_marketplace_report(text,uuid,text,text)'),
    to_regprocedure('public.review_marketplace_report(uuid,text,text)'),
    to_regprocedure('public.get_my_reviewable_service_items(uuid)'),
    to_regprocedure('public.submit_service_review(uuid,integer,text)'),
    to_regprocedure('public.review_service_rating(uuid,boolean,text)'),
    to_regprocedure('public.admin_complete_business_lead_erasure(uuid)')
  ];
  expected_backend_signatures regprocedure[] := array[
    to_regprocedure('public.capture_order_status_change()'),
    to_regprocedure('public.capture_seller_payout_event()'),
    to_regprocedure('public.handle_new_user()'),
    to_regprocedure('public.ledger_transaction_is_balanced(uuid)'),
    to_regprocedure('public.order_item_has_settled_refund(uuid)'),
    to_regprocedure('public.process_account_lifecycle_request()'),
    to_regprocedure('public.phase3_anonymize_deleted_profile_content()'),
    to_regprocedure('public.phase3_record_business_lead_erasure_event()')
  ];
  trusted_service_signatures regprocedure[] := array[
    to_regprocedure('public.get_account_deletion_product_files(uuid)'),
    to_regprocedure('public.phase3_anonymize_profile_content(uuid)'),
    to_regprocedure('public.record_digital_access_grant(uuid,text,text)'),
    to_regprocedure('public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)')
  ];
  actual_count integer;
  bad record;
begin
  select count(*) into actual_count
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public'
     and p.oid = any(expected_signatures)
     and p.prosecdef;

  if array_position(expected_signatures,null) is not null
     or array_position(expected_backend_signatures,null) is not null
     or array_position(trusted_service_signatures,null) is not null then
    raise exception 'SECURITY DEFINER signature allowlist unresolved: rpc index %, backend index %, trusted-service index %', array_position(expected_signatures,null), array_position(expected_backend_signatures,null), array_position(trusted_service_signatures,null);
  end if;

  if actual_count <> cardinality(expected_signatures) then
    raise exception 'Expected % SECURITY DEFINER RPCs, found %',
      cardinality(expected_signatures), actual_count;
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
       and p.oid = any(expected_signatures)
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
  expected_signatures regprocedure[] := array[
    to_regprocedure('public.can_read_digital_product_file(text,text)'),
    to_regprocedure('public.request_order_refund_items(uuid,jsonb,text)'),
    to_regprocedure('public.get_entitled_product_file(uuid)'),
    to_regprocedure('public.admin_advance_order(uuid,public.order_status,text)'),
    to_regprocedure('public.admin_review_order_refund(uuid,text,text)'),
    to_regprocedure('public.admin_review_account_lifecycle_request(uuid,text,text)'),
    to_regprocedure('public.admin_set_account_status(uuid,boolean,text)'),
    to_regprocedure('public.admin_review_seller_payout(uuid,text,text,text)'),
    to_regprocedure('public.apply_as_seller(text,text,text,text,text,text)'),
    to_regprocedure('public.cancel_account_deletion(uuid)'),
    to_regprocedure('public.cancel_seller_payout_request(uuid)'),
    to_regprocedure('public.cancel_unpaid_order(uuid)'),
    to_regprocedure('public.create_order(jsonb)'),
    to_regprocedure('public.get_seller_order_items()'),
    to_regprocedure('public.get_seller_payable_summary()'),
    to_regprocedure('public.is_admin()'),
    to_regprocedure('public.request_seller_payout(bigint,text)'),
    to_regprocedure('public.review_product_listing(uuid,boolean,text)'),
    to_regprocedure('public.review_seller_application(uuid,boolean,text)'),
    to_regprocedure('public.seller_record_service_event(uuid,text,text,text)'),
    to_regprocedure('public.submit_business_lead(uuid,text,text,text,text,text)'),
    to_regprocedure('public.review_phase3_listing(text,uuid,boolean,text)'),
    to_regprocedure('public.submit_marketplace_report(text,uuid,text,text)'),
    to_regprocedure('public.review_marketplace_report(uuid,text,text)'),
    to_regprocedure('public.get_my_reviewable_service_items(uuid)'),
    to_regprocedure('public.submit_service_review(uuid,integer,text)'),
    to_regprocedure('public.review_service_rating(uuid,boolean,text)'),
    to_regprocedure('public.admin_complete_business_lead_erasure(uuid)')
  ];
  expected_backend_signatures regprocedure[] := array[
    to_regprocedure('public.capture_order_status_change()'),
    to_regprocedure('public.capture_seller_payout_event()'),
    to_regprocedure('public.handle_new_user()'),
    to_regprocedure('public.ledger_transaction_is_balanced(uuid)'),
    to_regprocedure('public.order_item_has_settled_refund(uuid)'),
    to_regprocedure('public.process_account_lifecycle_request()'),
    to_regprocedure('public.phase3_anonymize_deleted_profile_content()'),
    to_regprocedure('public.phase3_record_business_lead_erasure_event()')
  ];
  trusted_service_signatures regprocedure[] := array[
    to_regprocedure('public.get_account_deletion_product_files(uuid)'),
    to_regprocedure('public.phase3_anonymize_profile_content(uuid)'),
    to_regprocedure('public.record_digital_access_grant(uuid,text,text)'),
    to_regprocedure('public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)')
  ];
  bad record;
begin
  if array_position(expected_signatures,null) is not null
     or array_position(expected_backend_signatures,null) is not null
     or array_position(trusted_service_signatures,null) is not null then
    raise exception 'SECURITY DEFINER signature allowlist contains an unresolved function';
  end if;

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
             and not (p.oid=any(expected_signatures)))
         or (p.oid=any(expected_backend_signatures)
             and (has_function_privilege('authenticated',p.oid,'EXECUTE')
                  or has_function_privilege('service_role',p.oid,'EXECUTE')))
         or (p.oid=any(trusted_service_signatures)
             and (has_function_privilege('authenticated',p.oid,'EXECUTE')
                  or not has_function_privilege('service_role',p.oid,'EXECUTE')))
         or (p.oid<>all(expected_signatures)
             and p.oid<>all(expected_backend_signatures)
             and p.oid<>all(trusted_service_signatures)
             and has_function_privilege('service_role',p.oid,'EXECUTE'))
       )
  loop
    raise exception 'Unexpected public SECURITY DEFINER exposure: %, PUBLIC=%, anon=%, authenticated=%, service_role=%, settings=%',
      bad.signature,bad.public_exec,bad.anon_exec,bad.auth_exec,bad.service_exec,bad.proconfig;
  end loop;
end
$all_definer_acl$;

-- Function ownership is part of the SECURITY DEFINER trust boundary.
-- In this Supabase schema, only the migration-owner roles may own public
-- SECURITY DEFINER functions; API roles must never own privileged functions.
do $definer_owner$
declare
  bad record;
begin
  for bad in
    select p.oid::regprocedure as signature,
           r.rolname as owner_name,
           r.rolsuper as owner_superuser,
           r.rolbypassrls as owner_bypasses_rls
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
      join pg_roles r on r.oid=p.proowner
     where n.nspname='public'
       and p.prosecdef
       and r.rolname not in ('postgres','supabase_admin')
  loop
    raise exception 'Unexpected SECURITY DEFINER owner: %, owner=%, superuser=%, bypassrls=%',
      bad.signature,bad.owner_name,bad.owner_superuser,bad.owner_bypasses_rls;
  end loop;
end
$definer_owner$;


-- Verify future postgres-owned public functions default to owner-only EXECUTE.
create function public.__rpc_default_acl_probe() returns integer language sql as 'select 1';
do $default_acl$
begin
  if has_function_privilege('anon','public.__rpc_default_acl_probe()','EXECUTE')
     or has_function_privilege('authenticated','public.__rpc_default_acl_probe()','EXECUTE')
     or has_function_privilege('service_role','public.__rpc_default_acl_probe()','EXECUTE')
     or exists (
       select 1
         from pg_proc p,
              lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
        where p.oid='public.__rpc_default_acl_probe()'::regprocedure
          and a.grantee=0 and a.privilege_type='EXECUTE'
     ) then
    raise exception 'Future public function default ACL is not owner-only';
  end if;
end
$default_acl$;
drop function public.__rpc_default_acl_probe();

select 'SECURITY DEFINER RPC ACL and search_path regression checks passed' as result;
