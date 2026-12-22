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
 v_token_c uuid:='89800000-0000-0000-0000-000000000001';
 v_status text;
 v_claim uuid;
 v_active boolean;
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

 -- A processing request must never bypass the 30-day cooling-off period,
 -- including after its lease expires and another Worker tries to reclaim it.
 update public.account_lifecycle_requests
    set scheduled_for=now()+interval '31 days'
  where id=v_request;
 begin
   perform public.prepare_account_deletion(v_request,v_token_b);
   raise exception 'Processing request bypassed the cooling-off period';
 exception when others then
   if sqlerrm='Processing request bypassed the cooling-off period' then raise; end if;
   if sqlerrm not like '%cooling-off period has not elapsed%' then raise; end if;
 end;
 update public.account_lifecycle_requests
    set worker_claimed_until=now()-interval '1 second'
  where id=v_request;
 if public.claim_account_deletion(v_request,v_token_c) is not null then
   raise exception 'Expired processing request bypassed the cooling-off period during reclaim';
 end if;
 update public.account_lifecycle_requests
    set scheduled_for=now()-interval '31 days'
  where id=v_request;
 if public.claim_account_deletion(v_request,v_token_b)
    is distinct from '89400000-0000-0000-0000-000000000001'::uuid then
   raise exception 'Eligible processing request could not be reclaimed after cooling-off';
 end if;
 if public.renew_account_deletion_claim(v_request,v_token_b) is distinct from true then
   raise exception 'Reclaimed worker could not renew its lease';
 end if;

 -- A stale token must not prepare/anonymize the account.
 begin
   perform public.prepare_account_deletion(v_request,v_token_a);
   raise exception 'Stale worker unexpectedly prepared account deletion';
 exception when others then
   if sqlerrm='Stale worker unexpectedly prepared account deletion' then raise; end if;
   if sqlerrm not like '%valid active deletion worker claim%' then raise; end if;
 end;
 select status,worker_claim_token into v_status,v_claim
   from public.account_lifecycle_requests where id=v_request;
 if v_status<>'processing' or v_claim is distinct from v_token_b then
   raise exception 'Stale prepare changed the active lease state';
 end if;

 -- A stale token must not complete/finalize the request.
 begin
   perform public.complete_account_deletion(v_request,v_token_a);
   raise exception 'Stale worker unexpectedly completed account deletion';
 exception when others then
   if sqlerrm='Stale worker unexpectedly completed account deletion' then raise; end if;
   if sqlerrm not like '%valid active deletion worker claim%' then raise; end if;
 end;
 select status,worker_claim_token into v_status,v_claim
   from public.account_lifecycle_requests where id=v_request;
 if v_status<>'processing' or v_claim is distinct from v_token_b then
   raise exception 'Stale completion changed the active lease state';
 end if;

 -- An expired token must not complete even if it still matches the row.
 update public.account_lifecycle_requests
    set worker_claimed_until=now()-interval '1 second'
  where id=v_request;
 begin
   perform public.complete_account_deletion(v_request,v_token_b);
   raise exception 'Expired worker unexpectedly completed account deletion';
 exception when others then
   if sqlerrm='Expired worker unexpectedly completed account deletion' then raise; end if;
   if sqlerrm not like '%valid active deletion worker claim%' then raise; end if;
 end;
 select status,worker_claim_token into v_status,v_claim
   from public.account_lifecycle_requests where id=v_request;
 if v_status<>'processing' or v_claim is distinct from v_token_b then
   raise exception 'Expired completion changed the request state';
 end if;
end $lease_renewal$;

-- Worker lease RPCs must remain unavailable to ordinary authenticated clients.
set local role authenticated;
do $client_acl$
declare
 v_request uuid:='89500000-0000-0000-0000-000000000001';
 v_token uuid:='89700000-0000-0000-0000-000000000001';
 v_fn text;
begin
 perform pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
 foreach v_fn in array array[
   'claim_account_deletion',
   'renew_account_deletion_claim',
   'prepare_account_deletion',
   'complete_account_deletion'
 ] loop
   begin
     if v_fn='claim_account_deletion' then
       execute 'select public.claim_account_deletion($1,$2)' using v_request,v_token;
     elsif v_fn='renew_account_deletion_claim' then
       execute 'select public.renew_account_deletion_claim($1,$2)' using v_request,v_token;
     elsif v_fn='prepare_account_deletion' then
       execute 'select public.prepare_account_deletion($1,$2)' using v_request,v_token;
     else
       execute 'select public.complete_account_deletion($1,$2)' using v_request,v_token;
     end if;
     raise exception 'Authenticated client unexpectedly invoked %',v_fn;
   exception when others then
     if sqlerrm like 'Authenticated client unexpectedly invoked %' then raise; end if;
     if sqlerrm not like '%Trusted backend required%' and sqlerrm not like '%permission denied%' then
       raise exception 'Unexpected denial for %: %',v_fn,sqlerrm;
     end if;
   end;
 end loop;
 perform pg_catalog.set_config('request.jwt.claim.role','service_role',true);
end $client_acl$;
reset role;


-- Verify the worker RPC security contract: invoker mode, pinned empty search_path,
-- backend-only EXECUTE grants, and no inherited PUBLIC/anon/authenticated access.
do $rpc_security_contract$
declare
  v_signature text;
  v_oid oid;
  v_is_definer boolean;
  v_config text[];
begin
  foreach v_signature in array array[
    'public.claim_account_deletion(uuid,uuid)',
    'public.renew_account_deletion_claim(uuid,uuid)',
    'public.prepare_account_deletion(uuid,uuid)',
    'public.complete_account_deletion(uuid,uuid)'
  ] loop
    v_oid := v_signature::regprocedure;
    select prosecdef,proconfig into strict v_is_definer,v_config
      from pg_catalog.pg_proc where oid=v_oid;
    if v_is_definer then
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
select 'Account deletion lease renewal and stale/expired token guards passed' as result;
