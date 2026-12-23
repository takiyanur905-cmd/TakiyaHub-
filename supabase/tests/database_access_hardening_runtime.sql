\set ON_ERROR_STOP on
begin;

-- Catalog/ACL regression checks: browser access is limited to the intended API.
do $database_access_acl$
declare
  v_oid oid;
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
    raise exception 'Browser roles retain direct lifecycle INSERT/UPDATE';
  end if;
  if not has_table_privilege('authenticated','public.account_lifecycle_requests','SELECT') then
    raise exception 'Authenticated lifecycle history SELECT was removed';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname='public' and tablename='account_lifecycle_requests'
       and cmd in ('INSERT','UPDATE','ALL')
  ) then
    raise exception 'Lifecycle write policies remain after moving writes to RPCs';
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

  for v_oid in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and p.oid = any(array[
         'public.request_account_deletion(text)'::regprocedure,
         'public.request_account_reactivation(text)'::regprocedure,
         'public.cancel_account_deletion(uuid)'::regprocedure,
         'public.admin_review_account_lifecycle_request(uuid,text,text)'::regprocedure,
         'public.admin_set_account_status(uuid,boolean,text)'::regprocedure
       ])
  loop
    if not (select p.prosecdef from pg_proc p where p.oid=v_oid) then
      raise exception 'Lifecycle write RPC % is not SECURITY DEFINER',v_oid::regprocedure;
    end if;
    if not exists (
      select 1 from pg_proc p
       where p.oid=v_oid and p.proconfig @> array['search_path=""']
    ) then
      raise exception 'Lifecycle write RPC % has no pinned empty search_path',v_oid::regprocedure;
    end if;
    if has_function_privilege('anon',v_oid,'EXECUTE')
       or has_function_privilege('service_role',v_oid,'EXECUTE')
       or not has_function_privilege('authenticated',v_oid,'EXECUTE') then
      raise exception 'Lifecycle write RPC % has an unexpected EXECUTE grant',v_oid::regprocedure;
    end if;
  end loop;
end
$database_access_acl$;

-- Create disposable identities. Existing fixtures are normalized for repeatability.
insert into auth.users(id,raw_user_meta_data) values
 ('91000000-0000-0000-0000-000000000001','{"display_name":"Database security owner A"}'),
 ('92000000-0000-0000-0000-000000000001','{"display_name":"Database security owner B"}'),
 ('93000000-0000-0000-0000-000000000001','{"display_name":"Database security admin"}'),
 ('94000000-0000-0000-0000-000000000001','{"display_name":"Database security target"}')
on conflict(id) do nothing;

update public.profiles set role='customer',is_active=true
 where id in ('91000000-0000-0000-0000-000000000001',
              '92000000-0000-0000-0000-000000000001',
              '94000000-0000-0000-0000-000000000001');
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
  v_approve_request uuid;
  v_reject_request uuid;
  v_cancel_request uuid;
  v_reactivation_request uuid;
  v_denied boolean := false;
begin
  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_a::text,true);
  v_approve_request := public.request_account_deletion('Security test approval request');
  v_cancel_request := public.request_account_deletion('Security test cancellation request');

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_b::text,true);
  v_reject_request := public.request_account_deletion('Security test rejection request');
  if public.cancel_account_deletion(v_approve_request) then
    raise exception 'A different customer cancelled owner A request';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_a::text,true);
  if not public.cancel_account_deletion(v_cancel_request) then
    raise exception 'Owner could not cancel their own deletion request';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_owner_b::text,true);
  begin
    perform public.admin_review_account_lifecycle_request(v_reject_request,'reject','Customer must not review requests');
  exception when others then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'A customer unexpectedly executed an Admin lifecycle review';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',v_admin::text,true);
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
     where user_id='91000000-0000-0000-0000-000000000001'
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
