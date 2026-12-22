\\set ON_ERROR_STOP on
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
