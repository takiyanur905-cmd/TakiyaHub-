\set ON_ERROR_STOP on
begin;

do $token_privacy$
declare
  v_oid oid := 'public.admin_review_account_lifecycle_request(uuid,text,text)'::regprocedure;
  v_definer boolean;
  v_config text[];
begin
  if has_column_privilege('authenticated','public.account_lifecycle_requests','worker_claim_token','select')
     or has_column_privilege('authenticated','public.account_lifecycle_requests','worker_claimed_until','select') then
    raise exception 'Authenticated clients must not read worker lease credentials';
  end if;
  if has_column_privilege('anon','public.account_lifecycle_requests','worker_claim_token','select')
     or has_column_privilege('anon','public.account_lifecycle_requests','worker_claimed_until','select') then
    raise exception 'Anonymous clients must not read worker lease credentials';
  end if;
  if not has_column_privilege('authenticated','public.account_lifecycle_requests','id','select')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','user_id','select')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','status','select')
     or not has_column_privilege('authenticated','public.account_lifecycle_requests','requested_at','select') then
    raise exception 'Account lifecycle history columns required by the UI are missing';
  end if;
  if not has_table_privilege('authenticated','public.account_lifecycle_requests','insert')
     or not has_table_privilege('authenticated','public.account_lifecycle_requests','update') then
    raise exception 'Account lifecycle request RPC and owner-cancel workflows lost required table privileges';
  end if;
  select prosecdef,proconfig into strict v_definer,v_config
    from pg_catalog.pg_proc where oid=v_oid;
  if not v_definer or not coalesce(v_config,'{}') @> array['search_path=""'] then
    raise exception 'Admin review must be SECURITY DEFINER with an empty pinned search_path';
  end if;
  if has_function_privilege('anon',v_oid,'EXECUTE')
     or not has_function_privilege('authenticated',v_oid,'EXECUTE') then
    raise exception 'Admin review RPC execute grants are too broad or incomplete';
  end if;
end $token_privacy$;

set local role authenticated;
select pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
do $denied_read$
begin
  begin
    execute 'select worker_claim_token from public.account_lifecycle_requests limit 1';
    raise exception 'Authenticated client unexpectedly read worker_claim_token';
  exception when insufficient_privilege then
    null;
  end;
end $denied_read$;
reset role;

rollback;
select 'account lifecycle worker-token privacy assertions passed' as result;
