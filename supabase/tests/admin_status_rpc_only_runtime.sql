\set ON_ERROR_STOP on
begin;

-- Isolate the direct-table bypass regression so it runs only after the
-- RPC-only INSERT policy migration has been applied to the disposable schema.
insert into auth.users(id,raw_user_meta_data) values
 ('92000000-0000-0000-0000-000000000001','{"display_name":"RPC-only Admin"}'),
 ('92100000-0000-0000-0000-000000000001','{"display_name":"Second RPC-only Admin"}')
on conflict(id) do nothing;

select set_config('request.jwt.claim.role','service_role',true);
update public.profiles set role='admin',is_active=true
 where id in ('92000000-0000-0000-0000-000000000001','92100000-0000-0000-0000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','92000000-0000-0000-0000-000000000001',true);

do $direct_admin_status_insert$
begin
  begin
    insert into public.account_lifecycle_requests(
      user_id,request_type,status,reason,target_active,reviewed_by,reviewed_at
    ) values (
      auth.uid(),'admin_status_change','requested',
      'Direct table bypass attempt',false,auth.uid(),now()
    );
    raise exception 'Direct Admin status INSERT bypassed RPC-only policy';
  exception
    when insufficient_privilege then
      null;
    when others then
      if sqlerrm='Direct Admin status INSERT bypassed RPC-only policy' then raise; end if;
      raise;
  end;
end
$direct_admin_status_insert$;

do $$ begin
  if (select is_active from public.profiles where id='92000000-0000-0000-0000-000000000001') is distinct from true then
    raise exception 'Direct Admin INSERT changed the invoking Admin account status';
  end if;
end $$;

reset role;
rollback;
select 'Admin status RPC-only INSERT regression passed' as result;
