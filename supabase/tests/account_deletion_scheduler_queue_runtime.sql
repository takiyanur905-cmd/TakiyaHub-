\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
select ('89900000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,
       '{"display_name":"Scheduled Deletion Queue Test"}'::jsonb
  from generate_series(1,6) n
on conflict(id) do nothing;

select set_config('request.jwt.claim.role','service_role',true);

insert into public.account_lifecycle_requests(
  id,user_id,request_type,status,reason,scheduled_for
) values
 ('89910000-0000-0000-0000-000000000001','89900000-0000-0000-0000-000000000001','deletion','approved','due request one',now()-interval '1 hour'),
 ('89910000-0000-0000-0000-000000000002','89900000-0000-0000-0000-000000000002','deletion','approved','due request two',now()-interval '2 hours'),
 ('89910000-0000-0000-0000-000000000003','89900000-0000-0000-0000-000000000003','deletion','approved','future request',now()+interval '1 day'),
 ('89910000-0000-0000-0000-000000000004','89900000-0000-0000-0000-000000000004','deletion','requested','not approved',now()-interval '1 day'),
 ('89910000-0000-0000-0000-000000000005','89900000-0000-0000-0000-000000000005','deletion','processing','active lease',now()-interval '1 day'),
 ('89910000-0000-0000-0000-000000000006','89900000-0000-0000-0000-000000000006','deletion','processing','expired lease retry',now()-interval '1 day');

insert into public.account_deletion_worker_claims(request_id,claim_token,claimed_until)
values
 ('89910000-0000-0000-0000-000000000005','89920000-0000-0000-0000-000000000005',now()+interval '5 minutes'),
 ('89910000-0000-0000-0000-000000000006','89920000-0000-0000-0000-000000000006',now()-interval '1 minute');

do $queue_test$
declare
  v_ids uuid[];
  v_signature regprocedure := 'public.list_due_account_deletion_requests(integer)'::regprocedure;
  v_definer boolean;
  v_config text[];
begin
  select array_agg(x order by x) into v_ids
    from public.list_due_account_deletion_requests(25) x;
  if v_ids is distinct from array[
    '89910000-0000-0000-0000-000000000001'::uuid,
    '89910000-0000-0000-0000-000000000002'::uuid,
    '89910000-0000-0000-0000-000000000006'::uuid
  ] then
    raise exception 'Due queue returned unexpected IDs: %',v_ids;
  end if;

  if (select count(*) from public.list_due_account_deletion_requests(1))<>1 then
    raise exception 'Queue batch limit was not enforced';
  end if;

  begin
    perform * from public.list_due_account_deletion_requests(0);
    raise exception 'Invalid batch limit was accepted';
  exception when others then
    if sqlerrm='Invalid batch limit was accepted' then raise; end if;
  end;

  select prosecdef,proconfig into strict v_definer,v_config
    from pg_catalog.pg_proc where oid=v_signature;
  if not v_definer or not coalesce(v_config,'{}') @> array['search_path=""'] then
    raise exception 'Queue RPC must be SECURITY DEFINER with an empty search_path';
  end if;
  if has_function_privilege('anon',v_signature,'EXECUTE')
     or has_function_privilege('authenticated',v_signature,'EXECUTE')
     or not has_function_privilege('service_role',v_signature,'EXECUTE') then
    raise exception 'Queue RPC ACL is not service-role-only';
  end if;
end
$queue_test$;

select set_config('request.jwt.claim.role','authenticated',true);
do $deny_test$
begin
  begin
    perform * from public.list_due_account_deletion_requests(10);
    raise exception 'Authenticated role was allowed to list due deletion requests';
  exception when others then
    if sqlerrm='Authenticated role was allowed to list due deletion requests' then raise; end if;
    if sqlerrm not like '%Trusted backend required%' then raise; end if;
  end;
end
$deny_test$;

rollback;
select 'Scheduled account deletion queue runtime checks passed' as result;
