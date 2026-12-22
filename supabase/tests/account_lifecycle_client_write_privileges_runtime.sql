\set ON_ERROR_STOP on
begin;

do $lifecycle_client_privileges$
begin
  if has_table_privilege('authenticated','public.account_lifecycle_requests','INSERT')
     or has_table_privilege('authenticated','public.account_lifecycle_requests','UPDATE') then
    raise exception 'Authenticated clients must not have table-wide lifecycle INSERT or UPDATE';
  end if;
  if not has_column_privilege('authenticated','public.account_lifecycle_requests','user_id','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','request_type','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','status','INSERT')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','reason','INSERT') then
    raise exception 'Owner lifecycle request insert fields are missing';
  end if;
  if has_column_privilege('authenticated','public.account_lifecycle_requests','worker_claim_token','INSERT')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','worker_claimed_until','INSERT')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','worker_claim_token','UPDATE')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','worker_claimed_until','UPDATE') then
    raise exception 'Browser roles must never write worker lease credentials';
  end if;
  if not has_column_privilege('authenticated','public.account_lifecycle_requests','status','UPDATE') then
    raise exception 'Owner cancellation status update privilege is missing';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname='public' and tablename='account_lifecycle_requests'
       and policyname='account_lifecycle_admin_update'
  ) then
    raise exception 'Admin browser sessions must use the reviewed lifecycle RPC, not direct row updates';
  end if;
end $lifecycle_client_privileges$;


-- Exercise the actual RLS boundary, not only catalog ACLs. All fixtures are
-- transactional and roll back at the end of this test.
insert into auth.users(id,raw_user_meta_data) values
 ('81000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle owner A"}'),
 ('82000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle owner B"}'),
 ('83000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle admin"}')
on conflict(id) do nothing;
update public.profiles set role='customer',is_active=true
 where id in ('81000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000001');
update public.profiles set role='admin',is_active=true
 where id='83000000-0000-0000-0000-000000000001';
insert into public.account_lifecycle_requests
 (id,user_id,request_type,status,reason)
values
 ('89500000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000001',
  'deletion','requested','Owner A deletion request for RLS test'),
 ('89500000-0000-0000-0000-000000000002','82000000-0000-0000-0000-000000000001',
  'deletion','requested','Owner B deletion request for RLS test');

-- Owner A may perform only the pending-deletion cancellation transition.
set local role authenticated;
select pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
select pg_catalog.set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
do $owner_identity$
begin
 if auth.uid()<>'81000000-0000-0000-0000-000000000001'::uuid then raise exception 'Owner JWT subject was not applied'; end if;
 if public.is_admin() then raise exception 'Customer fixture unexpectedly has Admin privileges'; end if;
end $owner_identity$;
update public.account_lifecycle_requests set status='cancelled'
 where id='89500000-0000-0000-0000-000000000001';
do $owner_cancel$
declare
 v_affected bigint;
begin
 if not exists(select 1 from public.account_lifecycle_requests
   where id='89500000-0000-0000-0000-000000000001' and status='cancelled') then
   raise exception 'Owner could not cancel own pending deletion';
 end if;
 -- Owner cannot approve their own deletion by changing status. RLS must
 -- affect zero rows; verify the persisted row rather than treating a test sentinel
 -- exception as proof of a denied write.
 begin
   update public.account_lifecycle_requests set status='approved'
    where id='89500000-0000-0000-0000-000000000001';
   get diagnostics v_affected = row_count;
   if v_affected <> 0 then
     raise exception 'Owner unexpectedly changed cancelled request to approved';
   end if;
   if (select status from public.account_lifecycle_requests
       where id='89500000-0000-0000-0000-000000000001') <> 'cancelled' then
     raise exception 'Cancelled owner request status was not preserved';
   end if;
 end;
end $owner_cancel$;

-- A different customer cannot cancel another customer's request (RLS returns 0 rows).
select pg_catalog.set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
update public.account_lifecycle_requests set status='cancelled'
 where id='89500000-0000-0000-0000-000000000001';
-- Switch back to owner A to inspect the row; owner B must not have changed it.
select pg_catalog.set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
do $cross_owner$
begin
 if (select status from public.account_lifecycle_requests
     where id='89500000-0000-0000-0000-000000000001')<>'cancelled' then
   raise exception 'Cross-owner request unexpectedly changed';
 end if;
end $cross_owner$;

-- Even an Admin browser JWT cannot directly update lifecycle rows; it must use
-- the SECURITY DEFINER authorization-checked review/status RPC.
select pg_catalog.set_config('request.jwt.claim.sub','83000000-0000-0000-0000-000000000001',true);
update public.account_lifecycle_requests set status='approved'
 where id='89500000-0000-0000-0000-000000000002';
-- Inspect persisted state as service_role so an RLS-hidden row cannot make
-- a failed/zero-row assertion pass through SQL NULL semantics.
reset role;
set local role service_role;
select pg_catalog.set_config('request.jwt.claim.role','service_role',true);
do $admin_direct_update$
begin
 if not exists(select 1 from public.account_lifecycle_requests
     where id='89500000-0000-0000-0000-000000000002' and status='requested') then
   raise exception 'Admin browser session directly changed lifecycle row or persisted fixture is missing';
 end if;
end $admin_direct_update$;
reset role;


set local role authenticated;
select pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
do $lease_write_denials$
begin
  begin
    execute $q$insert into public.account_lifecycle_requests
      (user_id,request_type,status,reason,worker_claim_token)
      values ('81000000-0000-0000-0000-000000000001','deletion','requested',
              'Unauthorized lease injection attempt','89600000-0000-0000-0000-000000000001')$q$;
    raise exception 'Authenticated client unexpectedly inserted a worker lease token';
  exception when insufficient_privilege then
    null;
  end;

  begin
    execute $q$update public.account_lifecycle_requests
       set worker_claimed_until=now()+interval '1 day'
     where id='89500000-0000-0000-0000-000000000001'$q$;
    raise exception 'Authenticated client unexpectedly modified worker lease expiry';
  exception when insufficient_privilege then
    null;
  end;
end $lease_write_denials$;
reset role;

rollback;
select 'account lifecycle client write-privilege assertions passed' as result;
