\set ON_ERROR_STOP on
begin;

-- Verify exact table/column grants and the current live lifecycle authorization model.
do $database_access_acl$
begin
  if has_table_privilege('authenticated','public.profiles','UPDATE') then
    raise exception 'Authenticated users retain table-wide UPDATE on profiles';
  end if;
  if not has_column_privilege('authenticated','public.profiles','display_name','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','phone','UPDATE') then
    raise exception 'Profile self-edit columns lost UPDATE';
  end if;
  if has_column_privilege('authenticated','public.profiles','id','UPDATE')
     or has_column_privilege('authenticated','public.profiles','role','UPDATE')
     or has_column_privilege('authenticated','public.profiles','is_active','UPDATE')
     or has_column_privilege('authenticated','public.profiles','created_at','UPDATE')
     or has_column_privilege('authenticated','public.profiles','updated_at','UPDATE') then
    raise exception 'Authenticated users retain protected profile UPDATE columns';
  end if;

  if not has_table_privilege('anon','public.products','SELECT')
     or not has_table_privilege('authenticated','public.products','SELECT') then
    raise exception 'Public catalog SELECT access was removed';
  end if;
  if has_table_privilege('anon','public.products','DELETE')
     or has_table_privilege('anon','public.products','TRUNCATE')
     or has_table_privilege('anon','public.products','REFERENCES')
     or has_table_privilege('anon','public.products','TRIGGER')
     or has_table_privilege('authenticated','public.products','DELETE')
     or has_table_privilege('authenticated','public.products','TRUNCATE')
     or has_table_privilege('authenticated','public.products','REFERENCES')
     or has_table_privilege('authenticated','public.products','TRIGGER') then
    raise exception 'Browser roles retain unnecessary products privileges';
  end if;

  if has_table_privilege('authenticated','public.account_lifecycle_requests','INSERT')
     or has_table_privilege('authenticated','public.account_lifecycle_requests','UPDATE') then
    raise exception 'Lifecycle table retains broad INSERT/UPDATE grants';
  end if;
  if not has_table_privilege('authenticated','public.account_lifecycle_requests','SELECT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','user_id','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','request_type','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','status','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reason','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','target_active','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_by','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_at','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_by','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_at','INSERT') then
    raise exception 'Required owner/Admin lifecycle INSERT column grants are missing';
  end if;
  if has_column_privilege('authenticated','public.account_lifecycle_requests','user_id','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','request_type','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','reason','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','status','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','admin_note','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_by','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_at','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','scheduled_for','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','completed_at','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','target_active','UPDATE') then
    raise exception 'Lifecycle state must not be directly client-updatable';
  end if;

  if not exists(select 1 from pg_policies where schemaname='public'
      and tablename='account_lifecycle_requests' and policyname='account_lifecycle_insert')
     or exists(select 1 from pg_policies where schemaname='public'
      and tablename='account_lifecycle_requests' and cmd='UPDATE') then
    raise exception 'Lifecycle INSERT policy missing or direct UPDATE RLS policy remains';
  end if;

  if not (select prosecdef from pg_proc where oid='public.admin_review_account_lifecycle_request(uuid,text,text)'::regprocedure)
     or not (select 'search_path=""' = any(proconfig) from pg_proc where oid='public.admin_review_account_lifecycle_request(uuid,text,text)'::regprocedure) then
    raise exception 'Lifecycle Admin review must be SECURITY DEFINER with an empty search_path';
  end if;
  if not has_function_privilege('authenticated','public.admin_review_account_lifecycle_request(uuid,text,text)','EXECUTE')
     or has_function_privilege('anon','public.admin_review_account_lifecycle_request(uuid,text,text)','EXECUTE')
     or has_function_privilege('service_role','public.admin_review_account_lifecycle_request(uuid,text,text)','EXECUTE') then
    raise exception 'Lifecycle Admin review RPC has unexpected EXECUTE grants';
  end if;
  if not (select prosecdef from pg_proc where oid='public.cancel_account_deletion(uuid)'::regprocedure)
     or not has_function_privilege('authenticated','public.cancel_account_deletion(uuid)','EXECUTE')
     or has_function_privilege('anon','public.cancel_account_deletion(uuid)','EXECUTE')
     or has_function_privilege('service_role','public.cancel_account_deletion(uuid)','EXECUTE') then
    raise exception 'Owner cancellation must use an authenticated-only SECURITY DEFINER RPC';
  end if;

  if exists (
    select 1 from pg_default_acl d
    cross join lateral aclexplode(d.defaclacl) a
    where d.defaclrole='postgres'::regrole
      and d.defaclnamespace='public'::regnamespace
      and d.defaclobjtype in ('r','S')
      and a.grantee in (0,'anon'::regrole,'authenticated'::regrole)
  ) then
    raise exception 'Future public tables/sequences still grant browser-role privileges';
  end if;
end
$database_access_acl$;

-- Synthetic users; the whole test rolls back and does not alter persistent data.
insert into auth.users(id,raw_user_meta_data) values
 ('91000000-0000-0000-0000-000000000001','{"display_name":"DB security owner A"}'),
 ('92000000-0000-0000-0000-000000000001','{"display_name":"DB security owner B"}'),
 ('93000000-0000-0000-0000-000000000001','{"display_name":"DB security Admin"}'),
 ('94000000-0000-0000-0000-000000000001','{"display_name":"DB security target"}')
on conflict(id) do nothing;
update public.profiles set role='customer',is_active=true
 where id in ('91000000-0000-0000-0000-000000000001',
              '92000000-0000-0000-0000-000000000001',
              '94000000-0000-0000-0000-000000000001');
update public.profiles set role='admin',is_active=true
 where id='93000000-0000-0000-0000-000000000001';

set local role authenticated;
select pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
do $lifecycle_column_grants_runtime$
declare
  v_a constant uuid := '91000000-0000-0000-0000-000000000001';
  v_b constant uuid := '92000000-0000-0000-0000-000000000001';
  v_admin constant uuid := '93000000-0000-0000-0000-000000000001';
  v_target constant uuid := '94000000-0000-0000-0000-000000000001';
  v_a_request uuid;
  v_b_request uuid;
  v_reactivation uuid;
  v_denied boolean;
begin
  perform pg_catalog.set_config('request.jwt.claim.sub',v_a::text,true);
  update public.profiles set display_name='Updated profile name',phone='01700000000' where id=v_a;
  v_a_request := public.request_account_deletion('Owner A requests account deletion');

  -- Column grants permit an INSERT, but RLS still prevents cross-owner writes.
  v_denied := false;
  begin
    insert into public.account_lifecycle_requests(user_id,request_type,status,reason)
    values(v_b,'deletion','requested','Cross-owner direct insert');
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then raise exception 'Owner A inserted a lifecycle request for Owner B'; end if;

  -- Lifecycle state transitions are RPC-only; even an owner cannot UPDATE the table.
  v_denied := false;
  begin
    update public.account_lifecycle_requests set status='approved' where id=v_a_request;
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then raise exception 'Owner A directly approved their own request'; end if;

  -- Table-level UPDATE is gone; protected profile fields cannot be changed.
  v_denied := false;
  begin
    update public.profiles set role='admin' where id=v_a;
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then raise exception 'Owner A directly changed their profile role'; end if;

  if not public.cancel_account_deletion(v_a_request) then
    raise exception 'Owner A could not cancel their own deletion request';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_b::text,true);
  v_b_request := public.request_account_deletion('Owner B requests account deletion');

  -- Non-admin cannot review another customer's request.
  v_denied := false;
  begin
    perform public.admin_review_account_lifecycle_request(v_b_request,'approve','Unauthorized customer review');
  exception when others then
    if sqlerrm not like '%Admin permission required%' then raise; end if;
    v_denied := true;
  end;
  if not v_denied then raise exception 'Customer unexpectedly reviewed a lifecycle request'; end if;

  -- Admin review remains SECURITY INVOKER and is authorized by the existing Admin RLS policy.
  perform pg_catalog.set_config('request.jwt.claim.sub',v_admin::text,true);
  perform public.admin_review_account_lifecycle_request(v_b_request,'approve','Approved in disposable security test');

  -- Admin status changes continue through the existing audited INSERT + trigger path.
  insert into public.account_lifecycle_requests(
    user_id,request_type,status,reason,target_active,reviewed_by,reviewed_at
  ) values (
    v_target,'admin_status_change','requested','Temporary security-test suspension',
    false,v_admin,now()
  );

  perform pg_catalog.set_config('request.jwt.claim.sub',v_target::text,true);
  v_reactivation := public.request_account_reactivation('Request reactivation in security test');
  if v_reactivation is null then raise exception 'Inactive user could not request reactivation'; end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_admin::text,true);
  perform public.admin_review_account_lifecycle_request(v_reactivation,'approve','Approved reactivation in disposable test');
end
$lifecycle_column_grants_runtime$;
reset role;

-- Verify trigger-driven status changes, Admin decisions and owner cancellation.
do $lifecycle_persisted$
begin
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='91000000-0000-0000-0000-000000000001'
      and request_type='deletion' and status='cancelled') then
    raise exception 'Owner cancellation did not persist in the test transaction';
  end if;
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='92000000-0000-0000-0000-000000000001'
      and request_type='deletion' and status='approved'
      and scheduled_for>=now()+interval '29 days') then
    raise exception 'Admin deletion approval or cooling-off period failed';
  end if;
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='94000000-0000-0000-0000-000000000001'
      and request_type='admin_status_change' and status='completed') then
    raise exception 'Admin account-status change was not audited/completed';
  end if;
  if not exists(select 1 from public.profiles
    where id='94000000-0000-0000-0000-000000000001' and is_active=true) then
    raise exception 'Admin-approved reactivation did not restore the target account';
  end if;
end
$lifecycle_persisted$;

rollback;
