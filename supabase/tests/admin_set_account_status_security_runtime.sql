\set ON_ERROR_STOP on
begin;

do $admin_status_rpc_acl$
declare
  v_oid oid := 'public.admin_set_account_status(uuid,boolean,text)'::regprocedure;
  v_definer boolean;
  v_config text[];
begin
  select prosecdef,proconfig into strict v_definer,v_config
    from pg_catalog.pg_proc where oid=v_oid;
  if not v_definer then
    raise exception 'Admin account status RPC must execute as SECURITY DEFINER';
  end if;
  if not coalesce(v_config,'{}') @> array['search_path=""'] then
    raise exception 'Admin account status RPC must pin an empty search_path';
  end if;
  if has_function_privilege('anon',v_oid,'EXECUTE')
     or has_function_privilege('service_role',v_oid,'EXECUTE')
     or not has_function_privilege('authenticated',v_oid,'EXECUTE') then
    raise exception 'Admin account status RPC EXECUTE ACL is too broad or incomplete';
  end if;
  if exists (
    select 1 from aclexplode(coalesce((select proacl from pg_proc where oid=v_oid),
                                      acldefault('f',(select proowner from pg_proc where oid=v_oid)))) a
     where a.grantee=0 and a.privilege_type='EXECUTE'
  ) then
    raise exception 'Admin account status RPC must not be executable by PUBLIC';
  end if;
end
$admin_status_rpc_acl$;

insert into auth.users(id,raw_user_meta_data) values
 ('83900000-0000-0000-0000-000000000001','{"display_name":"RPC status customer"}'),
 ('83900000-0000-0000-0000-000000000002','{"display_name":"RPC status target"}')
on conflict(id) do nothing;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','83900000-0000-0000-0000-000000000001',true);
do $non_admin$
begin
  begin
    perform public.admin_set_account_status(
      '83900000-0000-0000-0000-000000000002',false,'Unauthorized test attempt'
    );
    raise exception 'Non-admin unexpectedly changed account status';
  exception when others then
    if sqlerrm='Non-admin unexpectedly changed account status' then raise; end if;
    if sqlerrm<>'Admin permission required' then raise; end if;
  end;
end
$non_admin$;

rollback;
select 'Admin account status RPC security assertions passed' as result;
