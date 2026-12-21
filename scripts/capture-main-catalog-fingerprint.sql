-- READ-ONLY catalog fingerprint for TakiyaHub Main compatibility review.
-- Run in the Main SQL Editor as a SELECT only. This is NOT a backup,
-- schema replay, migration, or historical source recovery.
select jsonb_pretty(jsonb_build_object(
  'captured_at', now(),
  'database_version', current_setting('server_version'),
  'database_name', current_database(),
  'migration_ledger', (
    select jsonb_agg(jsonb_build_object('version',version,'name',name) order by version)
    from supabase_migrations.schema_migrations
  ),
  'public_relation_fingerprints', (
    with rels as (
      select c.oid,c.relname,c.relrowsecurity,c.relforcerowsecurity
      from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relkind in ('r','p')
    ), defs as (
      select r.*,
        (select string_agg(format('%s %s notnull=%s default=%s',a.attnum,a.attname,a.attnotnull,coalesce(pg_get_expr(d.adbin,d.adrelid),'')),'|' order by a.attnum)
         from pg_attribute a left join pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
         where a.attrelid=r.oid and a.attnum>0 and not a.attisdropped) cols,
        (select string_agg(pg_get_constraintdef(x.oid,true),'|' order by x.conname) from pg_constraint x where x.conrelid=r.oid) cons,
        (select string_agg(pg_get_indexdef(i.indexrelid),'|' order by i.indexrelid::regclass::text) from pg_index i where i.indrelid=r.oid) idx,
        (select string_agg(pg_get_triggerdef(t.oid,true),'|' order by t.tgname) from pg_trigger t where t.tgrelid=r.oid and not t.tgisinternal) trigs,
        (select string_agg(policyname||':'||cmd||':'||coalesce(qual,'')||':'||coalesce(with_check,''),'|' order by policyname)
         from pg_policies p where p.schemaname='public' and p.tablename=r.relname) policies
      from rels r
    )
    select jsonb_agg(jsonb_build_object(
      'table',relname,'rls',relrowsecurity,'force_rls',relforcerowsecurity,
      'catalog_md5',md5(concat_ws('~',cols,cons,idx,trigs,policies))
    ) order by relname) from defs
  ),
  'selected_function_fingerprints', (
    select jsonb_agg(jsonb_build_object(
      'function',p.oid::regprocedure::text,'security_definer',p.prosecdef,
      'search_path',p.proconfig,'acl',coalesce(p.proacl::text,'<default>'),
      'definition_md5',md5(pg_get_functiondef(p.oid))
    ) order by p.oid::regprocedure::text)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in (
      'get_entitled_product_file','can_read_digital_product_file','is_admin',
      'record_verified_order_payment','get_seller_payable_summary',
      'admin_review_seller_payout','request_seller_payout',
      'reject_ledger_mutation','capture_order_status_change','guard_profile_update',
      'capture_seller_payout_event','reject_seller_payout_event_mutation'
    )
  ),
  'public_rls_policies', (
    select jsonb_agg(jsonb_build_object(
      'table',tablename,'policy',policyname,'roles',roles,'command',cmd
    ) order by tablename,policyname)
    from pg_policies where schemaname='public'
  ),
  'private_storage_buckets', (
    select jsonb_agg(jsonb_build_object(
      'id',id,'public',public,'file_size_limit',file_size_limit,
      'allowed_mime_types',allowed_mime_types
    ) order by id)
    from storage.buckets where id in ('takiya-product-files','seller-application-documents')
  ),
  'row_counts', jsonb_build_object(
    'orders',(select count(*) from public.orders),
    'order_items',(select count(*) from public.order_items),
    'payment_records',(select count(*) from public.payment_records),
    'ledger_accounts',(select count(*) from public.ledger_accounts),
    'ledger_transactions',(select count(*) from public.ledger_transactions),
    'ledger_entries',(select count(*) from public.ledger_entries),
    'seller_payout_requests',(select count(*) from public.seller_payout_requests),
    'seller_payout_events',(select count(*) from public.seller_payout_events),
    'seller_applications',(select count(*) from public.seller_applications),
    'seller_application_documents',(select count(*) from public.seller_application_documents)
  )
));
