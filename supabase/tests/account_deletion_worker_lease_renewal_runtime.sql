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
rollback;
select 'Account deletion worker lease renewal runtime checks passed' as result;
