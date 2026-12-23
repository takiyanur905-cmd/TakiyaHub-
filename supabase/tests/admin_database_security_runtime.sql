\set ON_ERROR_STOP on
-- Admin / database security regression checks. Disposable PostgreSQL only.
do $admin_db_security$
declare
  v_missing text;
  v_count integer;
begin
  -- Every public table must keep RLS enabled.
  select string_agg(format('%I.%I',schemaname,tablename),', ')
    into v_missing
    from pg_tables
   where schemaname='public'
     and not coalesce((select c.relrowsecurity from pg_class c
       join pg_namespace n on n.oid=c.relnamespace
       where n.nspname=pg_tables.schemaname and c.relname=pg_tables.tablename),false);
  if v_missing is not null then
    raise exception 'RLS disabled on public tables: %',v_missing;
  end if;

  -- No SECURITY DEFINER RPC may be callable by anon or PUBLIC.
  select count(*) into v_count
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.prosecdef
     and (has_function_privilege('anon',p.oid,'EXECUTE')
       or exists (
         select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
          where acl.grantee=0 and acl.privilege_type='EXECUTE'
       ));
  if v_count<>0 then
    raise exception '% public SECURITY DEFINER functions remain executable by anon/PUBLIC',v_count;
  end if;

  -- All public SECURITY DEFINER functions must pin an empty search_path.
  select count(*) into v_count
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.prosecdef
     and not coalesce(p.proconfig @> array['search_path=""'],false);
  if v_count<>0 then
    raise exception '% public SECURITY DEFINER functions lack a pinned search_path',v_count;
  end if;

  -- Browser roles must not directly mutate financial/order state.
  if has_table_privilege('authenticated','public.ledger_accounts','INSERT')
    or has_table_privilege('authenticated','public.ledger_accounts','UPDATE')
    or has_table_privilege('authenticated','public.ledger_accounts','DELETE')
    or has_table_privilege('authenticated','public.ledger_entries','INSERT')
    or has_table_privilege('authenticated','public.ledger_entries','UPDATE')
    or has_table_privilege('authenticated','public.ledger_entries','DELETE')
    or has_table_privilege('authenticated','public.ledger_transactions','INSERT')
    or has_table_privilege('authenticated','public.ledger_transactions','UPDATE')
    or has_table_privilege('authenticated','public.ledger_transactions','DELETE')
    or has_table_privilege('authenticated','public.payment_records','INSERT')
    or has_table_privilege('authenticated','public.payment_records','UPDATE')
    or has_table_privilege('authenticated','public.payment_records','DELETE')
    or has_table_privilege('authenticated','public.seller_payout_requests','UPDATE')
    or has_table_privilege('authenticated','public.seller_payout_requests','DELETE') then
    raise exception 'Authenticated clients have direct write privileges on protected financial tables';
  end if;

  -- Only the intentional public catalog is available to anonymous clients.
  if has_table_privilege('anon','public.profiles','SELECT')
    or has_table_privilege('anon','public.seller_applications','SELECT')
    or has_table_privilege('anon','public.seller_application_documents','SELECT')
    or has_table_privilege('anon','public.seller_payout_requests','SELECT')
    or has_table_privilege('anon','public.payment_records','SELECT')
    or has_table_privilege('anon','public.ledger_entries','SELECT') then
    raise exception 'Anonymous role can read a private account, seller, payment or ledger table';
  end if;

  -- Admin-only queues must keep an explicit Admin predicate in their read policy.
  if not exists(select 1 from pg_policies where schemaname='public'
       and tablename='seller_applications' and cmd='SELECT' and qual ilike '%is_admin()%')
    or not exists(select 1 from pg_policies where schemaname='public'
       and tablename='payment_records' and cmd='SELECT' and qual ilike '%is_admin()%')
    or not exists(select 1 from pg_policies where schemaname='public'
       and tablename='ledger_entries' and cmd='SELECT' and qual ilike '%is_admin()%') then
    raise exception 'Admin-only read policies are missing their explicit Admin predicate';
  end if;
end
$admin_db_security$;
