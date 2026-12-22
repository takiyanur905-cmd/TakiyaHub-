\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values ('89800000-0000-0000-0000-000000000001','{}')
on conflict(id) do nothing;
select set_config('request.jwt.claim.role','service_role',true);

insert into public.account_lifecycle_requests(
 id,user_id,request_type,status,reason,scheduled_for
) values (
 '89900000-0000-0000-0000-000000000001',
 '89800000-0000-0000-0000-000000000001',
 'deletion','approved','Finalization retry runtime test',now()-interval '31 days'
);

do $finalization_retry$
declare
 v_request uuid:='89900000-0000-0000-0000-000000000001';
 v_user uuid:='89800000-0000-0000-0000-000000000001';
 v_token_a uuid:='89800000-0000-0000-0000-000000000002';
 v_token_b uuid:='89800000-0000-0000-0000-000000000003';
 v_status text;
 v_claim uuid;
begin
 if public.claim_account_deletion(v_request,v_token_a) is distinct from v_user then
   raise exception 'Initial worker claim failed';
 end if;

 -- Simulate the worker losing its lease after Auth deletion but before
 -- database finalization. The stale token must not consume the request.
 update public.account_lifecycle_requests
    set worker_claimed_until=now()-interval '1 second'
  where id=v_request;

 begin
   perform public.complete_account_deletion(v_request,v_token_a);
   raise exception 'Expired worker unexpectedly finalized the request';
 exception when others then
   if sqlerrm='Expired worker unexpectedly finalized the request' then raise; end if;
   if sqlerrm not like '%valid active deletion worker claim%' then raise; end if;
 end;

 select status,worker_claim_token into v_status,v_claim
   from public.account_lifecycle_requests where id=v_request;
 if v_status<>'processing' or v_claim is distinct from v_token_a then
   raise exception 'Failed finalization changed lifecycle state';
 end if;

 -- A retry acquires a fresh lease and can finalize the same request.
 if public.claim_account_deletion(v_request,v_token_b) is distinct from v_user then
   raise exception 'Retry worker could not reclaim expired lease';
 end if;
 perform public.complete_account_deletion(v_request,v_token_b);

 select status,worker_claim_token into v_status,v_claim
   from public.account_lifecycle_requests where id=v_request;
 if v_status<>'completed' or v_claim is not null then
   raise exception 'Retry did not atomically complete and consume the lease';
 end if;

 -- Completion is single-use; a duplicate finalizer must be rejected.
 begin
   perform public.complete_account_deletion(v_request,v_token_b);
   raise exception 'Consumed worker token unexpectedly finalized twice';
 exception when others then
   if sqlerrm='Consumed worker token unexpectedly finalized twice' then raise; end if;
   if sqlerrm not like '%valid active deletion worker claim%' then raise; end if;
 end;
end $finalization_retry$;

rollback;
select 'Account deletion finalization retry and single-use lease test passed' as result;
