\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values ('89400000-0000-0000-0000-000000000001','{"display_name":"Deletion Lease Test"}')
on conflict(id) do nothing;
select set_config('request.jwt.claim.role','service_role',true);
insert into public.account_lifecycle_requests(
  id,user_id,request_type,status,reason,scheduled_for
) values (
  '89500000-0000-0000-0000-000000000001',
  '89400000-0000-0000-0000-000000000001',
  'deletion','approved','Atomic lease runtime test',now()-interval '31 days'
);

do $lease_runtime$
declare
  v_request uuid := '89500000-0000-0000-0000-000000000001';
  v_user uuid := '89400000-0000-0000-0000-000000000001';
  v_a uuid := '89600000-0000-0000-0000-000000000001';
  v_b uuid := '89700000-0000-0000-0000-000000000001';
  v_c uuid := '89800000-0000-0000-0000-000000000001';
  v_claimed uuid;
begin
  v_claimed := public.claim_account_deletion(v_request,v_a);
  if v_claimed is distinct from v_user then
    raise exception 'Initial worker claim failed';
  end if;
  if public.claim_account_deletion(v_request,v_b) is not null then
    raise exception 'A second worker acquired an unexpired lease';
  end if;
  if public.renew_account_deletion_claim(v_request,v_a) is distinct from true then
    raise exception 'Active worker could not renew its lease';
  end if;
  if public.renew_account_deletion_claim(v_request,v_b) is distinct from false then
    raise exception 'A different worker renewed the active lease';
  end if;
  if public.release_account_deletion_claim(v_request,v_a) is distinct from true then
    raise exception 'An unprepared worker could not release its claim';
  end if;
  if public.release_account_deletion_claim(v_request,v_a) is distinct from false then
    raise exception 'A released claim was released twice';
  end if;

  v_claimed := public.claim_account_deletion(v_request,v_b);
  if v_claimed is distinct from v_user then
    raise exception 'Released request could not be claimed by the next worker';
  end if;
  if exists(select 1 from public.get_account_deletion_product_files(v_user)) then
    raise exception 'Unexpected private file found for empty lease test seller';
  end if;
  if public.prepare_account_deletion(v_request,v_b) is distinct from v_user then
    raise exception 'Worker could not prepare account deletion';
  end if;
  if not exists (
    select 1 from public.account_deletion_worker_claims
     where request_id=v_request and claim_token=v_b and prepared_at is not null
  ) then
    raise exception 'Preparation was not recorded on the active lease';
  end if;

  update public.account_deletion_worker_claims
     set claimed_until=now()-interval '1 second'
   where request_id=v_request and claim_token=v_b;
  if public.renew_account_deletion_claim(v_request,v_b) is distinct from false then
    raise exception 'Expired worker renewed its lease';
  end if;
  v_claimed := public.claim_account_deletion(v_request,v_c);
  if v_claimed is distinct from v_user then
    raise exception 'Expired prepared lease could not be reclaimed';
  end if;
  if public.renew_account_deletion_claim(v_request,v_b) is distinct from false then
    raise exception 'Previous worker renewed after its lease was reclaimed';
  end if;
  if public.renew_account_deletion_claim(v_request,v_c) is distinct from true then
    raise exception 'New lease owner could not renew';
  end if;
  if public.prepare_account_deletion(v_request,v_c) is distinct from v_user then
    raise exception 'New lease owner could not safely retry preparation';
  end if;

  -- A stale token must not prepare or complete after another worker owns
  -- the lease, even when the current worker has already prepared the request.
  begin
    perform public.prepare_account_deletion(v_request,v_b);
    raise exception 'Stale worker unexpectedly prepared account deletion';
  exception when others then
    if sqlerrm='Stale worker unexpectedly prepared account deletion' then raise; end if;
    if sqlerrm not like '%valid active deletion worker claim%' then raise; end if;
  end;
  begin
    perform public.complete_account_deletion(v_request,v_b);
    raise exception 'Stale worker unexpectedly completed account deletion';
  exception when others then
    if sqlerrm='Stale worker unexpectedly completed account deletion' then raise; end if;
    if sqlerrm not like '%valid prepared worker claim%' then raise; end if;
  end;
  if not exists (
    select 1
      from public.account_lifecycle_requests r
      join public.account_deletion_worker_claims c on c.request_id=r.id
     where r.id=v_request and r.status='processing'
       and c.claim_token=v_c and c.prepared_at is not null
  ) then
    raise exception 'Stale worker changed the active prepared lease';
  end if;

  -- Even the matching token must not complete after its lease expires.
  update public.account_deletion_worker_claims
     set claimed_until=now()-interval '1 second'
   where request_id=v_request and claim_token=v_c;
  begin
    perform public.complete_account_deletion(v_request,v_c);
    raise exception 'Expired worker unexpectedly completed account deletion';
  exception when others then
    if sqlerrm='Expired worker unexpectedly completed account deletion' then raise; end if;
    if sqlerrm not like '%valid prepared worker claim%' then raise; end if;
  end;
  if not exists (
    select 1
      from public.account_lifecycle_requests r
      join public.account_deletion_worker_claims c on c.request_id=r.id
     where r.id=v_request and r.status='processing'
       and c.claim_token=v_c and c.prepared_at is not null
       and c.claimed_until<=now()
  ) then
    raise exception 'Expired completion changed the request or lease state';
  end if;

  -- A new worker can reclaim the expired prepared lease and safely finalize it.
  v_claimed := public.claim_account_deletion(v_request,v_a);
  if v_claimed is distinct from v_user then
    raise exception 'Expired prepared lease could not be reclaimed after rejection';
  end if;
  perform public.complete_account_deletion(v_request,v_a);

  if not exists (
    select 1 from public.account_lifecycle_requests
     where id=v_request and status='completed' and completed_at is not null
  ) then
    raise exception 'Deletion request was not finalized';
  end if;
  if exists (
    select 1 from public.account_deletion_worker_claims where request_id=v_request
  ) then
    raise exception 'Completed deletion retained a worker claim';
  end if;
end
$lease_runtime$;

do $rpc_acl$
declare
  v_signature text;
  v_oid oid;
  v_definer boolean;
  v_config text[];
begin
  foreach v_signature in array array[
    'public.claim_account_deletion(uuid,uuid)',
    'public.renew_account_deletion_claim(uuid,uuid)',
    'public.release_account_deletion_claim(uuid,uuid)',
    'public.prepare_account_deletion(uuid,uuid)',
    'public.complete_account_deletion(uuid,uuid)'
  ] loop
    v_oid := v_signature::regprocedure;
    select prosecdef,proconfig into strict v_definer,v_config
      from pg_catalog.pg_proc where oid=v_oid;
    if v_definer then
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
  select prosecdef,proconfig into strict v_definer,v_config
    from pg_catalog.pg_proc
   where oid='public.get_account_deletion_product_files(uuid)'::regprocedure;
  if not v_definer then
    raise exception 'Trusted file enumerator must run as SECURITY DEFINER';
  end if;
  if not coalesce(v_config,'{}') @> array['search_path=""'] then
    raise exception 'Trusted file enumerator must pin an empty search_path';
  end if;
  if has_function_privilege('anon','public.get_account_deletion_product_files(uuid)'::regprocedure,'EXECUTE')
     or has_function_privilege('authenticated','public.get_account_deletion_product_files(uuid)'::regprocedure,'EXECUTE')
     or not has_function_privilege('service_role','public.get_account_deletion_product_files(uuid)'::regprocedure,'EXECUTE') then
    raise exception 'Trusted file enumerator EXECUTE ACL is not service-role-only';
  end if;
  if pg_catalog.to_regprocedure('public.prepare_account_deletion(uuid)') is not null
     or pg_catalog.to_regprocedure('public.complete_account_deletion(uuid)') is not null then
    raise exception 'Unleased legacy deletion RPC overloads remain callable';
  end if;
  if has_table_privilege('authenticated','public.account_deletion_worker_claims','SELECT')
     or has_table_privilege('anon','public.account_deletion_worker_claims','SELECT') then
    raise exception 'Browser roles can inspect private worker claim tokens';
  end if;
end
$rpc_acl$;

rollback;
select 'Account deletion atomic lease runtime checks passed' as result;
