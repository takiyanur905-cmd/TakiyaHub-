\set ON_ERROR_STOP on
begin;
insert into auth.users(id,raw_user_meta_data)
values ('89400000-0000-0000-0000-000000000001','{}')
on conflict(id) do nothing;
select set_config('request.jwt.claim.role','service_role',true);
insert into public.account_lifecycle_requests(
 id,user_id,request_type,status,reason,scheduled_for
) values (
 '89500000-0000-0000-0000-000000000001',
 '89400000-0000-0000-0000-000000000001',
 'deletion','approved','Lease renewal runtime test',now()-interval '31 days'
);
do $lease_renewal$
declare
 v_request uuid:='89500000-0000-0000-0000-000000000001';
 v_token_a uuid:='89600000-0000-0000-0000-000000000001';
 v_token_b uuid:='89700000-0000-0000-0000-000000000001';
begin
 if public.claim_account_deletion(v_request,v_token_a)
    is distinct from '89400000-0000-0000-0000-000000000001'::uuid then
   raise exception 'Initial worker claim failed';
 end if;
 if public.renew_account_deletion_claim(v_request,v_token_a) is distinct from true then
   raise exception 'Active worker could not renew its lease';
 end if;
 if public.renew_account_deletion_claim(v_request,v_token_b) is distinct from false then
   raise exception 'Stale worker renewed another worker lease';
 end if;
 update public.account_lifecycle_requests
    set worker_claimed_until=now()-interval '1 second'
  where id=v_request;
 if public.renew_account_deletion_claim(v_request,v_token_a) is distinct from false then
   raise exception 'Expired worker renewed its expired lease';
 end if;
 if public.claim_account_deletion(v_request,v_token_b)
    is distinct from '89400000-0000-0000-0000-000000000001'::uuid then
   raise exception 'Expired lease could not be reclaimed';
 end if;
 if public.renew_account_deletion_claim(v_request,v_token_a) is distinct from false then
   raise exception 'Previous worker renewed after lease was reclaimed';
 end if;
 if public.renew_account_deletion_claim(v_request,v_token_b) is distinct from true then
   raise exception 'New owner could not renew reclaimed lease';
 end if;
end $lease_renewal$;

-- Verify the worker RPC security contract: invoker mode, pinned empty search_path,
-- backend-only EXECUTE grants, and no inherited PUBLIC/anon/authenticated access.
do $rpc_security_contract$
declare
  v_signature text;
  v_oid oid;
  v_config text[];
begin
  foreach v_signature in array array[
    'public.claim_account_deletion(uuid,uuid)',
    'public.renew_account_deletion_claim(uuid,uuid)',
    'public.prepare_account_deletion(uuid,uuid)',
    'public.complete_account_deletion(uuid,uuid)'
  ] loop
    v_oid := v_signature::regprocedure;
    select prosecdef,proconfig into strict v_config
      from pg_catalog.pg_proc where oid=v_oid;
    if (select prosecdef from pg_catalog.pg_proc where oid=v_oid) then
      raise exception 'Worker RPC must remain SECURITY INVOKER: %',v_signature;
    end if;
    if not coalesce(v_config,'{}') @> array['search_path=""'] then
      raise exception 'Worker RPC must pin an empty search_path: %',v_signature;
    end if;
    if has_function_privilege('anon',v_oid,'EXECUTE')
       or has_function_privilege('authenticated',v_oid,'EXECUTE') then
      raise exception 'Untrusted role can execute worker RPC: %',v_signature;
    end if;
    if not has_function_privilege('service_role',v_oid,'EXECUTE') then
      raise exception 'Trusted backend cannot execute worker RPC: %',v_signature;
    end if;
  end loop;
end $rpc_security_contract$;

rollback;
select 'Account deletion worker lease renewal runtime checks passed' as result;
