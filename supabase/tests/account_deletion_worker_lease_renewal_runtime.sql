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

rollback;
select 'Account deletion lease renewal and stale/expired token guards passed' as result;
