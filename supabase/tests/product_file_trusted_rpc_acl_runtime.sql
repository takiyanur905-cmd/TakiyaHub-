\set ON_ERROR_STOP on
-- Disposable full-schema test: trusted file evidence RPCs must be callable only
-- by service_role, with an empty search_path and an explicit service-role JWT.
do $trusted_rpc_acl$
declare
  signature regprocedure;
  bad record;
  expected regprocedure[] := array[
    to_regprocedure('public.record_product_file_content_validation(uuid,text,text,bigint,text,uuid,timestamptz)'),
    to_regprocedure('public.record_product_file_malware_scan(uuid,text,text,text,text,text,text,bigint,uuid,timestamptz,timestamptz)')
  ];
begin
  if array_position(expected,null) is not null then
    raise exception 'Trusted product-file RPC is missing from the disposable schema';
  end if;
  foreach signature in array expected loop
    select p.prosecdef,p.proconfig,
      exists(select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
        where a.grantee=0 and a.privilege_type='EXECUTE') as public_exec,
      has_function_privilege('anon',p.oid,'EXECUTE') as anon_exec,
      has_function_privilege('authenticated',p.oid,'EXECUTE') as auth_exec,
      has_function_privilege('service_role',p.oid,'EXECUTE') as service_exec
      into bad
      from pg_proc p where p.oid=signature;
    if not bad.prosecdef
       or bad.proconfig is null
       or not ('search_path=""'=any(bad.proconfig))
       or bad.public_exec or bad.anon_exec or bad.auth_exec
       or not bad.service_exec then
      raise exception 'Trusted product-file RPC ACL/config failed: %, PUBLIC=%, anon=%, auth=%, service=%, config=%',
        signature,bad.public_exec,bad.anon_exec,bad.auth_exec,bad.service_exec,bad.proconfig;
    end if;
  end loop;
end
$trusted_rpc_acl$;

-- The scanner worker may read evidence, but must not write around the
-- SECURITY DEFINER recorder. Direct DML would bypass object/hash validation.
do $malware_scan_table_acl$
begin
  if not has_table_privilege('service_role','public.product_file_malware_scans','SELECT') then
    raise exception 'service_role must be able to read malware scan evidence';
  end if;
  if has_table_privilege('service_role','public.product_file_malware_scans','INSERT')
     or has_table_privilege('service_role','public.product_file_malware_scans','UPDATE')
     or has_table_privilege('service_role','public.product_file_malware_scans','DELETE') then
    raise exception 'service_role can bypass the trusted malware scan recording RPC';
  end if;
end
$malware_scan_table_acl$;

begin;
set local role service_role;
select set_config('request.jwt.claim.role','',true);
do $missing_claim$
begin
  begin
    perform public.record_product_file_content_validation(
      '72000000-0000-0000-0000-000000000043',
      '72000000-0000-0000-0000-000000000043/content.pdf',
      'application/pdf',1024,repeat('a',64),
      '51000000-0000-0000-0000-000000000044'::uuid,now()
    );
    raise exception 'Content-validation RPC accepted missing role claim';
  exception when others then
    if sqlerrm='Content-validation RPC accepted missing role claim' then raise; end if;
    if sqlerrm not like '%Trusted service role required%' then raise; end if;
  end;
  begin
    perform public.record_product_file_malware_scan(
      '72000000-0000-0000-0000-000000000043',
      '72000000-0000-0000-0000-000000000043/content.pdf',
      'clean','ClamAV','1.4.3','28000/2026-12-28',
      repeat('a',64),1024,
      '51000000-0000-0000-0000-000000000044'::uuid,now(),now()
    );
    raise exception 'Malware-scan RPC accepted missing role claim';
  exception when others then
    if sqlerrm='Malware-scan RPC accepted missing role claim' then raise; end if;
    if sqlerrm not like '%Trusted scanner service role required%' then raise; end if;
  end;
end
$missing_claim$;
rollback;

select 'Trusted product-file RPC ACL and JWT claim tests passed' as result;
