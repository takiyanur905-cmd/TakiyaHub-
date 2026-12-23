\set ON_ERROR_STOP on
begin;

-- Catalog/ACL regression checks: browser access is limited to the intended API.
do $database_access_acl$
declare
  v_oid oid;
  v_expected_definer boolean;
  v_actual_count integer;
begin
  if has_table_privilege('authenticated','public.profiles','UPDATE') then
    raise exception 'Authenticated users still have table-wide UPDATE on profiles';
  end if;
  if not has_column_privilege('authenticated','public.profiles','display_name','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','phone','UPDATE') then
    raise exception 'The intended self-editable profile columns lost UPDATE';
  end if;
  if has_column_privilege('authenticated','public.profiles','role','UPDATE')
     or has_column_privilege('authenticated','public.profiles','is_active','UPDATE') then
    raise exception 'Authenticated users can update protected profile columns';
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
    raise exception 'Browser roles retain unnecessary products table privileges';
  end if;

  if has_table_privilege('authenticated','public.account_lifecycle_requests','INSERT')
     or has_table_privilege('authenticated','public.account_lifecycle_requests','UPDATE') then
    raise exception 'Browser roles retain table-wide lifecycle INSERT/UPDATE';
  end if;
  if not has_table_privilege('authenticated','public.account_lifecycle_requests','SELECT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','user_id','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','request_type','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','status','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reason','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','status','UPDATE') then
    raise exception 'Owner lifecycle request/cancellation column grants are missing';
  end if;
  if has_column_privilege('authenticated','public.account_lifecycle_requests','target_active','INSERT')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_by','INSERT')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','reviewed_at','INSERT')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','admin_note','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','scheduled_for','UPDATE') then
    raise exception 'Browser roles retain Admin-only lifecycle write columns';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname='public' and tablename='account_lifecycle_requests'
       and policyname in ('account_lifecycle_admin_insert','account_lifecycle_admin_update')
  ) then
    raise exception 'Direct Admin lifecycle write policies remain';
  end if;
  if not exists (
    select 1 from pg_policies
     where schemaname='public' and tablename='account_lifecycle_requests'
       and policyname='account_lifecycle_owner_insert' and cmd='INSERT'
  ) or not exists (
    select 1 from pg_policies
     where schemaname='public' and tablename='account_lifecycle_requests'
       and policyname='account_lifecycle_owner_cancel' and cmd='UPDATE'
  ) then
    raise exception 'Owner-scoped lifecycle RLS policies were removed';
  end if;

  if exists (
    select 1
      from pg_default_acl d
      cross join lateral aclexplode(d.defaclacl) a
     where d.defaclrole='postgres'::regrole
       and d.defaclnamespace='public'::regnamespace
       and d.defaclobjtype='r'
       and a.grantee in (0,'anon'::regrole,'authenticated'::regrole)
  ) then
    raise exception 'Future public tables still receive browser-role default grants';
  end if;
  if exists (
    select 1
      from pg_default_acl d
      cross join lateral aclexplode(d.defaclacl) a
     where d.defaclrole='postgres'::regrole
       and d.defaclnamespace='public'::regnamespace
       and d.defaclobjtype='S'
       and a.grantee in (0,'anon'::regrole,'authenticated'::regrole)
  ) then
    raise exception 'Future public sequences still receive browser-role default grants';
  end if;

  select count(*) into v_actual_count
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public'
     and p.proname in ('request_account_deletion','request_account_reactivation',
                       'cancel_account_deletion','admin_review_account_lifecycle_request',
                       'admin_set_account_status');
  if v_actual_count <> 5 then
    raise exception 'Expected five lifecycle RPCs, found %',v_actual_count;
  end if;

  for v_oid in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and p.proname in ('request_account_deletion','request_account_reactivation',
                         'cancel_account_deletion','admin_review_account_lifecycle_request',
                         'admin_set_account_status')
  loop
    select p.prosecdef into v_expected_definer
      from pg_proc p where p.oid=v_oid;
    if v_oid::regprocedure::text in (
      'admin_review_account_lifecycle_request(uuid,text,text)',
      'admin_set_account_status(uuid,boolean,text)'
    ) then
      if not v_expected_definer then
        raise exception 'Admin lifecycle RPC % must be SECURITY DEFINER',v_oid::regprocedure;
      end if;
    elsif v_expected_definer then
      raise exception 'Owner lifecycle RPC % must remain SECURITY INVOKER',v_oid::regprocedure;
    end if;
    if not exists (
      select 1 from pg_proc p
       where p.oid=v_oid and p.proconfig @> array['search_path=""']
    ) then
      raise exception 'Lifecycle RPC % has no pinned empty search_path',v_oid::regprocedure;
    end if;
    if has_function_privilege('anon',v_oid,'EXECUTE')
       or has_function_privilege('service_role',v_oid,'EXECUTE')
       or not has_function_privilege('authenticated',v_oid,'EXECUTE') then
      raise exception 'Lifecycle RPC % has an unexpected EXECUTE grant',v_oid::regprocedure;
    end if;
  end loop;
end
$database_access_acl$;

-- Create disposable identities. Existing fixtures are normalized for repeatability.
insert into auth.users(id,raw_user_meta_data) values
 ('91000000-0000-0000-0000-000000000001','{"display_name":"Database security owner A"}'),
 ('92000000-0000-0000-0000-000000000001','{"display_name":"Database security owner B"}'),
 ('93000000-0000-0000-0000-000000000001','{"display_name":"Database security admin"}'),
 ('94000000-0000-0000-0000-000000000001','{"display_name":"Database security target"}'),
 ('95000000-0000-0000-0000-000000000001','{"display_name":"Database security owner C"}')
on conflict(id) do nothing;

update public.profiles set role='customer',is_active=true
 where id in ('91000000-0000-0000-0000-000000000001',
              '92000000-0000-0000-0000-000000000001',
              '94000000-0000-0000-0000-000000000001',
              '95000000-0000-0000-0000-000000000001');
update public.profiles set role='admin',is_active=true
 where id='93000000-0000-0000-0000-000000000001';

-- Exercise the real browser-role RPC path with owner A, owner B and Admin JWTs.
set local role authenticated;
select pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
do $lifecycle_rpc_runtime$
declare
  v_owner_a constant uuid := '91000000-0000-0000-0000-000000000001';
  v_owner_b constant uuid := '92000000-0000-0000-0000-000000000001';
  v_admin constant uuid := '93000000-0000-0000-0000-000000000001';
  v_target constant uuid := '94000000-0000-0000-0000-000000000001';
  v_owner_c constant uuid := '95000000-0000-0000-0000-000000000001';
  v_approve_request uuid;
  v_reject_request uuid;
  v_cancel_request uuid;
  v_reactivation_request uuid;
  v_denied boolean := false;
  v_affected bigint;
begin
  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_a::text,true);
  v_approve_request := public.request_account_deletion('Security test approval request');

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_c::text,true);
  v_cancel_request := public.request_account_deletion('Security test cancellation request');

  -- Owner RLS cannot insert a request on behalf of a different customer.
  v_denied := false;
  begin
    insert into public.account_lifecycle_requests(user_id,request_type,status,reason)
    values(v_owner_b,'deletion','requested','Cross-owner direct insert attempt');
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'Owner C directly inserted a lifecycle request for owner B';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_b::text,true);
  v_reject_request := public.request_account_deletion('Security test rejection request');
  if public.cancel_account_deletion(v_approve_request) then
    raise exception 'A different customer cancelled owner A request';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_c::text,true);
  if not public.cancel_account_deletion(v_cancel_request) then
    raise exception 'Owner could not cancel their own deletion request';
  end if;

  -- Owner C cannot approve their own request by writing the status column directly.
  update public.account_lifecycle_requests set status='approved'
   where id=v_cancel_request;
  get diagnostics v_affected = row_count;
  if v_affected <> 0 then
    raise exception 'Owner directly approved their own deletion request';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_b::text,true);
  v_denied := false;
  begin
    perform public.admin_review_account_lifecycle_request(v_reject_request,'reject','Customer must not review requests');
  exception when others then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'A customer unexpectedly executed an Admin lifecycle review';
  end if;
  v_denied := false;
  begin
    perform public.admin_set_account_status(v_target,false,'Customer must not deactivate another account');
  exception when others then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'A customer unexpectedly executed the Admin account-status RPC';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_admin::text,true);
  -- Direct Admin INSERT/UPDATE is not an allowed path.
  begin
    insert into public.account_lifecycle_requests
      (user_id,request_type,status,reason,target_active,reviewed_by,reviewed_at)
    values(v_target,'admin_status_change','requested','Direct Admin insert attempt',false,v_admin,now());
    raise exception 'Admin unexpectedly inserted a status-change request directly';
  exception when insufficient_privilege then
    null;
  end;
  update public.account_lifecycle_requests set status='approved'
   where id=v_reject_request;
  get diagnostics v_affected = row_count;
  if v_affected <> 0 then
    raise exception 'Admin directly updated a lifecycle request';
  end if;

  perform public.admin_review_account_lifecycle_request(v_approve_request,'approve','Approved in disposable security test');
  perform public.admin_review_account_lifecycle_request(v_reject_request,'reject','Rejected in disposable security test');
  perform public.admin_set_account_status(v_target,false,'Deactivate target in disposable security test');

  perform pg_catalog.set_config('request.jwt.claim.sub',v_target::text,true);
  v_reactivation_request := public.request_account_reactivation('Request reactivation in disposable security test');
  if v_reactivation_request is null then
    raise exception 'Inactive user could not request reactivation';
  end if;
end
$lifecycle_rpc_runtime$;
reset role;

-- Inspect persisted outcomes as the database owner, not through RLS-filtered rows.
do $lifecycle_persisted$
begin
  if not exists (
    select 1 from public.account_lifecycle_requests
     where user_id='91000000-0000-0000-0000-000000000001'
       and request_type='deletion' and status='approved'
       and scheduled_for >= now()+interval '29 days'
  ) then
    raise exception 'Admin approval did not persist the scheduled deletion';
  end if;
  if not exists (
    select 1 from public.account_lifecycle_requests
     where user_id='92000000-0000-0000-0000-000000000001'
       and request_type='deletion' and status='rejected'
  ) then
    raise exception 'Admin rejection did not persist';
  end if;
  if not exists (
    select 1 from public.account_lifecycle_requests
     where user_id='95000000-0000-0000-0000-000000000001'
       and request_type='deletion' and status='cancelled'
  ) then
    raise exception 'Owner cancellation did not persist';
  end if;
  if not exists (
    select 1 from public.profiles
     where id='94000000-0000-0000-0000-000000000001' and is_active=false
  ) then
    raise exception 'Admin status RPC did not deactivate the target account';
  end if;
  if not exists (
    select 1 from public.account_lifecycle_requests
     where user_id='94000000-0000-0000-0000-000000000001'
       and request_type='reactivation' and status='requested'
  ) then
    raise exception 'Inactive account reactivation request did not persist';
  end if;
end
$lifecycle_persisted$;

rollback;
