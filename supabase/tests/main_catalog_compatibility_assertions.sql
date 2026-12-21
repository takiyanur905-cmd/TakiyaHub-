\set ON_ERROR_STOP on
-- Structural contract assertions for the disposable Main marketplace compatibility fixture.
-- Run AFTER canonical marketplace migrations 001-010 and the four fixture-only
-- Main compatibility sources, but BEFORE the proposed refund migration.
-- This is not a historical migration replay and must never run on hosted Main.

do $$ begin
  if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relkind in ('r','p')) <> 14 then
    raise exception 'Main compatibility fixture must contain exactly 14 current public marketplace tables';
  end if;
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') and not c.relrowsecurity
  ) then raise exception 'Every Main public marketplace table must have RLS enabled'; end if;
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') and c.relforcerowsecurity
  ) then raise exception 'Unexpected FORCE ROW LEVEL SECURITY drift in Main compatibility fixture'; end if;

  if not exists(select 1 from pg_type where typnamespace='public'::regnamespace and typname='order_status'
    and exists(select 1 from pg_enum where enumtypid=pg_type.oid and enumlabel='refunded')) then
    raise exception 'Main order_status refunded enum label is missing';
  end if;
  if not exists(select 1 from pg_constraint where conrelid='public.payment_records'::regclass
    and conname='payment_records_status_check'
    and pg_get_constraintdef(oid) like '%verified%'
    and pg_get_constraintdef(oid) like '%partially_refunded%'
    and pg_get_constraintdef(oid) like '%refunded%') then
    raise exception 'Main payment status constraint does not accept the three recorded states';
  end if;

  if not exists(select 1 from information_schema.columns where table_schema='public'
    and table_name='seller_applications' and column_name='business_identifier_type')
    or not exists(select 1 from information_schema.columns where table_schema='public'
    and table_name='seller_applications' and column_name='business_identifier_number')
    or not exists(select 1 from pg_class where oid='public.seller_application_documents'::regclass and relrowsecurity)
    then raise exception 'Main seller legal-document schema is incomplete'; end if;

  if not has_column_privilege('authenticated','public.profiles','display_name','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','phone','UPDATE')
     or has_column_privilege('authenticated','public.profiles','role','UPDATE')
     or has_column_privilege('authenticated','public.profiles','is_active','UPDATE') then
    raise exception 'Main profile column-level update grants do not match the live contract';
  end if;

  if not exists(select 1 from pg_constraint where conrelid='public.product_files'::regclass
    and conname='product_files_mime_type_allowlist' and convalidated) then
    raise exception 'Main product-file MIME allowlist is missing or not validated';
  end if;
  if not exists(select 1 from storage.buckets where id='takiya-product-files'
    and public=false and file_size_limit=52428800
    and allowed_mime_types @> array['application/pdf','application/zip','application/epub+zip','text/plain','text/csv','image/jpeg','image/png','image/webp','audio/mpeg','audio/mp4','video/mp4']::text[]
    and cardinality(allowed_mime_types)=14) then
    raise exception 'Main product Storage bucket settings do not match the captured catalog';
  end if;
  if not exists(select 1 from storage.buckets where id='seller-application-documents'
    and public=false and file_size_limit=10485760
    and allowed_mime_types=array['application/pdf','image/jpeg','image/png']::text[]) then
    raise exception 'Main seller-document Storage bucket settings do not match the captured catalog';
  end if;

  if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='record_verified_order_payment'
      and p.prosecdef
      and pg_get_functiondef(p.oid) like '%Initial zero-commission policy requires total Seller NET to equal captured amount%'
      and pg_get_functiondef(p.oid) like '%Largest remainders receive residual minor units%'
      and pg_get_functiondef(p.oid) like '%public.ledger_transaction_is_balanced%') then
    raise exception 'Main Seller NET payment RPC body does not match recovered live source';
  end if;
  if not has_function_privilege('service_role','public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE')
     or has_function_privilege('authenticated','public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE')
     or has_function_privilege('anon','public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE') then
    raise exception 'Main payment RPC must remain service-role only';
  end if;
  if not exists(select 1 from public.ledger_accounts where code='2200'
    and account_type='liability' and currency='BDT' and is_active) then
    raise exception 'Main retained-liability account 2200 is missing';
  end if;

  if not exists(select 1 from pg_constraint where conrelid='public.seller_payout_requests'::regclass
    and conname='seller_payout_status_actor_consistency' and convalidated)
    or not exists(select 1 from pg_trigger where tgrelid='public.seller_payout_requests'::regclass
    and tgname='seller_payout_event_capture' and not tgisinternal)
    or not exists(select 1 from pg_trigger where tgrelid='public.seller_payout_events'::regclass
    and tgname='seller_payout_events_immutable' and not tgisinternal)
    then raise exception 'Main payout maker-checker or append-only event contract is incomplete'; end if;

  if not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects'
    and policyname='takiyah_private_read' and qual like '%can_read_digital_product_file%')
    or not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname='get_entitled_product_file'
        and pg_get_functiondef(p.oid) like '%pr.status=''verified''%')
    or not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname='can_read_digital_product_file'
        and pg_get_functiondef(p.oid) like '%pr.status=''verified''%') then
    raise exception 'Main pre-refund download entitlement baseline is not reproduced';
  end if;

  if (select count(*) from pg_policies where schemaname='public') <> 22 then
    raise exception 'Main public RLS policy inventory differs from captured 22-policy baseline';
  end if;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='seller_application_documents'
    and policyname='seller_application_documents_owner_insert' and cmd='INSERT')
    or not exists(select 1 from pg_policies where schemaname='public' and tablename='seller_application_documents'
    and policyname='seller_application_documents_owner_admin_read' and cmd='SELECT') then
    raise exception 'Main seller document owner/admin policies are missing';
  end if;
end $$;

select 'Main marketplace catalog compatibility assertions passed' as result;
