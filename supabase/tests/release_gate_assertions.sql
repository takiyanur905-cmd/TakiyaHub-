-- TakiyaHub automated database Release Gate assertions.
-- Run only on a disposable isolated PostgreSQL clone after the canonical main migrations
-- and separately reviewed maker-checker migration have been applied.
-- This script fails loudly when required security boundaries are missing.
-- It does not replace real JWT role tests, payment provider tests or external review.

do $$
declare
  v_table text;
  v_routine text;
  v_bucket_public boolean;
  v_bucket_limit bigint;
  v_count integer;
begin
  foreach v_table in array array[
    'profiles','seller_applications','products','orders','order_items',
    'ledger_accounts','ledger_transactions','ledger_entries',
    'payment_records','product_files','order_status_events','seller_payout_requests'
  ] loop
    if not exists (
      select 1
      from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and c.relrowsecurity=true
    ) then
      raise exception 'RLS missing or table absent: public.%',v_table;
    end if;
  end loop;

  -- Global exposed-schema invariant: every ordinary or partitioned table in
  -- public must have RLS enabled, including tables added after this allowlist.
  -- Keep the explicit list above for critical-table presence; this dynamic
  -- inventory prevents a newly introduced public table from escaping RLS checks.
  if exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid=c.relnamespace
     where n.nspname='public'
       and c.relkind in ('r','p')
       and not c.relrowsecurity
  ) then
    select string_agg(format('%I',c.relname), ', ' order by c.relname)
      into v_table
      from pg_class c
      join pg_namespace n on n.oid=c.relnamespace
     where n.nspname='public'
       and c.relkind in ('r','p')
       and not c.relrowsecurity;
    raise exception 'RLS is not enabled on every public table; missing: %',v_table;
  end if;

  select b.public,b.file_size_limit into v_bucket_public,v_bucket_limit
  from storage.buckets b where b.id='takiya-product-files';
  if not found or v_bucket_public is distinct from false then
    raise exception 'Digital product storage bucket is absent or public';
  end if;
  if v_bucket_limit is distinct from 52428800::bigint then
    raise exception 'Digital product Storage size limit must be exactly 50 MiB';
  end if;
  if not exists (
    select 1 from storage.buckets b
     where b.id='takiya-product-files'
       and b.public=false
       and cardinality(b.allowed_mime_types)=14
  ) then
    raise exception 'Product Storage MIME allowlist must contain exactly 14 types on a private bucket';
  end if;

  if not exists (
    select 1 from pg_constraint
     where conrelid='public.product_files'::regclass
       and conname='product_files_mime_type_allowlist'
       and convalidated
  ) then
    raise exception 'Product-file MIME allowlist constraint is missing or not validated';
  end if;

  if has_function_privilege('anon',
       'public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE')
     or has_function_privilege('authenticated',
       'public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE')
     or not has_function_privilege('service_role',
       'public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE') then
    raise exception 'Payment posting RPC privilege boundary is incorrect';
  end if;

  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='storage' and c.relname='objects' and c.relrowsecurity=true
  ) then
    raise exception 'Storage object RLS is not enabled';
  end if;

  if has_table_privilege('anon','public.orders','INSERT')
     or has_table_privilege('authenticated','public.orders','INSERT')
     or has_table_privilege('authenticated','public.orders','UPDATE')
     or has_table_privilege('authenticated','public.orders','DELETE') then
    raise exception 'Browser roles have direct order mutation privileges';
  end if;

  if has_table_privilege('authenticated','public.ledger_entries','INSERT')
     or has_table_privilege('authenticated','public.ledger_entries','UPDATE')
     or has_table_privilege('authenticated','public.ledger_entries','DELETE') then
    raise exception 'Browser roles have direct ledger mutation privileges';
  end if;

  if has_table_privilege('anon','public.payment_records','SELECT')
     or has_table_privilege('authenticated','public.payment_records','INSERT')
     or has_table_privilege('authenticated','public.payment_records','UPDATE')
     or has_table_privilege('authenticated','public.payment_records','DELETE')
     or has_table_privilege('anon','public.product_files','SELECT')
     or has_table_privilege('authenticated','public.product_files','DELETE') then
    raise exception 'Payment or product-file metadata table grants are too broad';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='takiyah_private_upload' and cmd='INSERT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='takiyah_private_read' and cmd='SELECT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='takiyah_private_update' and cmd='UPDATE'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='takiyah_private_delete' and cmd='DELETE'
  ) then
    raise exception 'One or more private Storage policies are missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='product_files'
      and policyname='product_files_owner_admin_read' and cmd='SELECT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='product_files'
      and policyname='product_files_seller_insert' and cmd='INSERT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='product_files'
      and policyname='product_files_seller_update' and cmd='UPDATE'
  ) then
    raise exception 'One or more product-file metadata ownership policies are missing';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='payment_records' and column_name='currency'
  ) then
    raise exception 'Payment currency is not stored';
  end if;

  -- Every browser-facing RPC must be callable by authenticated users only.
  if not has_function_privilege('authenticated','public.apply_as_seller(text,text,text,text,text,text)','EXECUTE')
     or has_function_privilege('anon','public.apply_as_seller(text,text,text,text,text,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.review_seller_application(uuid,boolean,text)','EXECUTE')
     or has_function_privilege('anon','public.review_seller_application(uuid,boolean,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.review_product_listing(uuid,boolean,text)','EXECUTE')
     or has_function_privilege('anon','public.review_product_listing(uuid,boolean,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.create_order(jsonb)','EXECUTE')
     or has_function_privilege('anon','public.create_order(jsonb)','EXECUTE')
     or not has_function_privilege('authenticated','public.cancel_unpaid_order(uuid)','EXECUTE')
     or has_function_privilege('anon','public.cancel_unpaid_order(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.get_entitled_product_file(uuid)','EXECUTE')
     or has_function_privilege('anon','public.get_entitled_product_file(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.is_admin()','EXECUTE')
     or has_function_privilege('anon','public.is_admin()','EXECUTE') then
    raise exception 'One or more authenticated RPC privilege boundaries are incorrect';
  end if;

  if not has_function_privilege('authenticated','public.get_seller_order_items()','EXECUTE')
     or has_function_privilege('anon','public.get_seller_order_items()','EXECUTE') then
    raise exception 'Seller order RPC grants are incorrect';
  end if;

  if not has_function_privilege('authenticated','public.admin_advance_order(uuid,public.order_status,text)','EXECUTE')
     or has_function_privilege('anon','public.admin_advance_order(uuid,public.order_status,text)','EXECUTE') then
    raise exception 'Admin order RPC grants are incorrect';
  end if;

  foreach v_routine in array array[
    'handle_new_user','is_admin','apply_as_seller','review_seller_application',
    'review_product_listing','create_order','cancel_unpaid_order',
    'get_entitled_product_file','can_read_digital_product_file','record_verified_order_payment',
    'capture_order_status_change','admin_advance_order','get_seller_order_items','request_seller_payout','cancel_seller_payout_request',
    'admin_review_seller_payout'
  ] loop
    if not exists (
      select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname=v_routine and p.prosecdef
        and exists (
          select 1 from unnest(coalesce(p.proconfig,array[]::text[])) as settings(setting)
          where settings.setting like 'search_path=%'
        )
    ) then
      raise exception 'SECURITY DEFINER function missing or fixed search_path absent: %',v_routine;
    end if;
  end loop;

  if not exists (
    select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='ledger_transactions'
      and t.tgname='ledger_transactions_immutable' and not t.tgisinternal
  ) or not exists (
    select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='ledger_entries'
      and t.tgname='ledger_entries_immutable' and not t.tgisinternal
  ) then
    raise exception 'Ledger immutability triggers are missing';
  end if;

  if has_column_privilege('authenticated','public.profiles','role','UPDATE')
     or has_column_privilege('authenticated','public.profiles','is_active','UPDATE')
     or has_column_privilege('authenticated','public.profiles','id','UPDATE')
     or has_column_privilege('authenticated','public.profiles','created_at','UPDATE')
     or has_column_privilege('authenticated','public.profiles','updated_at','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','display_name','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','phone','UPDATE') then
    raise exception 'Authenticated users may update only profile display_name and phone columns';
  end if;

  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='seller_application_documents' and c.relrowsecurity
  ) or not exists (
    select 1 from storage.buckets where id='seller-application-documents' and public=false
      and file_size_limit=10485760
  ) then raise exception 'Private seller-application evidence storage or RLS is missing'; end if;
  if has_table_privilege('anon','public.seller_application_documents','SELECT')
     or has_table_privilege('anon','public.seller_application_documents','INSERT')
     or has_table_privilege('authenticated','public.seller_application_documents','UPDATE')
     or has_table_privilege('authenticated','public.seller_application_documents','TRUNCATE')
     or not has_table_privilege('authenticated','public.seller_application_documents','INSERT')
     or not has_table_privilege('authenticated','public.seller_application_documents','SELECT') then
    raise exception 'Seller application evidence table grants are too broad or incomplete';
  end if;
  if not has_function_privilege('authenticated','public.apply_as_seller(text,text,text,text,text,text)','EXECUTE')
     or to_regprocedure('public.apply_as_seller(text,text,text,text)') is not null
     or has_function_privilege('anon','public.apply_as_seller(text,text,text,text,text,text)','EXECUTE') then
    raise exception 'Seller application RPC must require the qualifying business identifier';
  end if;
  if not exists (
    select 1 from pg_policies where schemaname='storage' and tablename='objects'
      and policyname='seller_app_docs_insert' and cmd='INSERT'
  ) or not exists (
    select 1 from pg_policies where schemaname='storage' and tablename='objects'
      and policyname='seller_app_docs_read' and cmd='SELECT'
  ) then raise exception 'Private seller application Storage policies are missing'; end if;

  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='guard_profile_update'
      and pg_get_functiondef(p.oid) like '%current_user not in%'
  ) then
    raise exception 'Trusted database-admin profile bootstrap guard is missing';
  end if;

  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='review_product_listing'
      and pg_get_functiondef(p.oid) like '%storage.objects%'
      and pg_get_functiondef(p.oid) like '%o.name=v_file.object_path%'
      and pg_get_functiondef(p.oid) like '%v_file.uploaded_by <> v_seller_id%'
      and pg_get_functiondef(p.oid) like '%Required private product file is missing or metadata does not match its listing%'
  ) then
    raise exception 'Digital listing approval does not verify the real private Storage object';
  end if;

  if not has_function_privilege('authenticated','public.get_seller_payable_summary()','EXECUTE')
     or has_function_privilege('anon','public.get_seller_payable_summary()','EXECUTE')
     or not exists (
       select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
       where n.nspname='public' and p.proname='get_seller_payable_summary' and p.prosecdef
         and exists(select 1 from unnest(coalesce(p.proconfig,array[]::text[])) s(setting) where s.setting like 'search_path=%')
     ) then
    raise exception 'Seller payable summary RPC security boundary is incorrect';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_accounts'
      and column_name='seller_id'
  ) or not exists (
    select 1 from pg_indexes
    where schemaname='public' and tablename='ledger_accounts'
      and indexname='ledger_accounts_one_seller_payable'
  ) then
    raise exception 'Seller-specific payable ledger account schema is missing';
  end if;

  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_review_seller_payout'
      and pg_get_functiondef(p.oid) like '%account_type=''liability''%'
      and pg_get_functiondef(p.oid) like '%ledger_transaction_is_balanced%'
  ) then
    raise exception 'Payout settlement must use seller liability account and balanced journal validation';
  end if;

  if has_table_privilege('authenticated','public.seller_payout_requests','INSERT')
     or has_table_privilege('authenticated','public.seller_payout_requests','UPDATE')
     or has_table_privilege('authenticated','public.seller_payout_requests','DELETE')
     or not has_function_privilege('authenticated','public.request_seller_payout(bigint,text)','EXECUTE')
     or has_function_privilege('anon','public.request_seller_payout(bigint,text)','EXECUTE')
     or not has_function_privilege('authenticated','public.cancel_seller_payout_request(uuid)','EXECUTE')
     or has_function_privilege('anon','public.cancel_seller_payout_request(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.admin_review_seller_payout(uuid,text,text,text)','EXECUTE')
     or has_function_privilege('anon','public.admin_review_seller_payout(uuid,text,text,text)','EXECUTE') then
    raise exception 'Seller payout request table or RPC grants are too broad or incomplete';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='seller_payout_requests'
      and policyname='seller_payout_requests_owner_admin_read' and cmd='SELECT'
  ) then raise exception 'Seller payout owner/admin read policy is missing'; end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='order_status_events'
      and policyname='order_status_events_admin_read'
  ) then
    raise exception 'Admin-only order status audit policy is missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='products'
      and policyname='products_public_read' and cmd='SELECT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='seller_applications'
      and policyname='seller_apps_select_owner_admin' and cmd='SELECT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='orders'
      and policyname='orders_customer_read' and cmd='SELECT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='order_items'
      and policyname='order_items_customer_seller_admin_read' and cmd='SELECT'
  ) then
    raise exception 'One or more core marketplace access policies are missing';
  end if;

  -- Maker-checker payout controls must exist before any payout is enabled.
  if not exists (select 1 from information_schema.columns where table_schema='public' and table_name='seller_payout_requests' and column_name='approved_at')
     or not exists (select 1 from information_schema.columns where table_schema='public' and table_name='seller_payout_requests' and column_name='rejected_at')
     or not exists (select 1 from information_schema.columns where table_schema='public' and table_name='seller_payout_requests' and column_name='rejection_reason') then
    raise exception 'Payout lifecycle timestamps or rejection reason are missing';
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.seller_payout_requests'::regclass
      and conname='seller_payout_status_actor_consistency'
      and pg_get_constraintdef(oid) like '%reviewed_by = approved_by%'
      and pg_get_constraintdef(oid) like '%reviewed_at = approved_at%'
      and pg_get_constraintdef(oid) like '%reviewed_by = rejected_by%'
      and pg_get_constraintdef(oid) like '%reviewed_at = rejected_at%'
      and pg_get_constraintdef(oid) like '%paid_by IS NOT NULL%'
      and pg_get_constraintdef(oid) like '%paid_at IS NOT NULL%'
      and pg_get_constraintdef(oid) like '%approved_by <> paid_by%'
      and pg_get_constraintdef(oid) like '%status = ''requested''%reviewed_by IS NULL%reviewed_at IS NULL%'
      and pg_get_constraintdef(oid) like '%status = ''cancelled''%reviewed_by IS NULL%reviewed_at IS NULL%'
  ) then
    raise exception 'Legacy reviewer fields must preserve approval/rejection attribution after settlement';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid='public.seller_payout_requests'::regclass
      and conname='seller_payout_approval_actor_time_pair' and convalidated
  ) or not exists (
    select 1 from pg_constraint
    where conrelid='public.seller_payout_requests'::regclass
      and conname='seller_payout_rejection_actor_time_reason' and convalidated
  ) or not exists (
    select 1 from pg_constraint
    where conrelid='public.seller_payout_requests'::regclass
      and conname='seller_payout_status_actor_consistency' and convalidated
  ) then
    raise exception 'Payout actor/time/status constraints are missing or not validated';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema='public' and table_name='seller_payout_requests' and column_name='approved_by')
     or not exists (select 1 from information_schema.columns where table_schema='public' and table_name='seller_payout_requests' and column_name='paid_by')
     or not exists (select 1 from information_schema.columns where table_schema='public' and table_name='seller_payout_requests' and column_name='rejected_by') then
    raise exception 'Payout maker-checker actor columns are missing';
  end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_review_seller_payout'
      and pg_get_functiondef(p.oid) like '%v_request.approved_by=auth.uid()%'
      and pg_get_functiondef(p.oid) like '%A different finance administrator must confirm settlement%'
  ) then raise exception 'Payout settlement does not enforce a different approver and payer'; end if;
  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='seller_payout_events' and c.relrowsecurity=true
  ) or not exists (
    select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='seller_payout_requests'
      and t.tgname='seller_payout_event_capture' and not t.tgisinternal
  ) then raise exception 'Append-only payout event capture is missing'; end if;
  if not exists (
    select 1 from pg_trigger tr join pg_class c on c.oid=tr.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='seller_payout_events'
      and tr.tgname='seller_payout_events_immutable' and not tr.tgisinternal
  ) then raise exception 'Payout audit history is not protected as append-only'; end if;
  if not exists (
    select 1 from pg_trigger tr join pg_class c on c.oid=tr.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='seller_payout_events'
      and tr.tgname='seller_payout_events_no_truncate' and not tr.tgisinternal
  ) then raise exception 'Payout audit history can be truncated'; end if;
  if not has_table_privilege('authenticated','public.seller_payout_events','SELECT')
     or has_table_privilege('authenticated','public.seller_payout_events','INSERT')
     or has_table_privilege('authenticated','public.seller_payout_events','UPDATE')
     or has_table_privilege('authenticated','public.seller_payout_events','DELETE')
     or has_table_privilege('authenticated','public.seller_payout_events','TRUNCATE')
     or has_table_privilege('anon','public.seller_payout_events','SELECT')
     or has_table_privilege('anon','public.seller_payout_events','INSERT')
     or has_table_privilege('anon','public.seller_payout_events','UPDATE')
     or has_table_privilege('anon','public.seller_payout_events','DELETE')
     or has_table_privilege('anon','public.seller_payout_events','TRUNCATE')
     or not exists (
       select 1 from pg_policies
       where schemaname='public' and tablename='seller_payout_events'
         and policyname='seller_payout_events_owner_admin_read'
         and cmd='SELECT'
         and qual like '%is_admin%'
         and qual like '%seller_payout_requests%'
         and qual like '%seller_id%'
     ) then
    raise exception 'Payout event log grants or seller/admin read isolation are incorrect';
  end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='capture_seller_payout_event'
      and p.prosecdef
      and exists (
        select 1 from unnest(coalesce(p.proconfig,array[]::text[])) s(setting)
        where s.setting like 'search_path=%'
      )
  ) or has_function_privilege('anon','public.capture_seller_payout_event()','EXECUTE')
    or has_function_privilege('authenticated','public.capture_seller_payout_event()','EXECUTE') then
    raise exception 'Payout event capture function ownership boundary or ACL is incorrect';
  end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='capture_seller_payout_event'
      and pg_get_functiondef(p.oid) like '%if tg_op = ''INSERT'' then%'
      and pg_get_functiondef(p.oid) like '%v_status_changed%'
  ) then raise exception 'Payout event trigger does not safely capture initial INSERTs'; end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_review_seller_payout'
      and pg_get_functiondef(p.oid) like '%A rejection reason of at least 5 characters is required%'
  ) then raise exception 'Payout rejection reason is not mandatory'; end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='capture_seller_payout_event'
      and pg_get_functiondef(p.oid) like '%seller_payout_events%'
  ) or exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_review_seller_payout'
      and pg_get_functiondef(p.oid) like '%insert into public.seller_payout_events%'
  ) then raise exception 'Payout event audit must be captured exactly once by the status trigger'; end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='get_entitled_product_file'
      and pg_get_functiondef(p.oid) like '%join public.payment_records pr%'
      and pg_get_functiondef(p.oid) like '%pr.status in (''verified'',''partially_refunded'')%'
      and pg_get_functiondef(p.oid) like '%not public.order_item_has_settled_refund(oi.id)%'
      and pg_get_functiondef(p.oid) like '%p.status=''published''%'
      and pg_get_functiondef(p.oid) like '%p.status=''archived''%'
      and pg_get_functiondef(p.oid) like '%seller_profile.role=''seller''%'
       and pg_get_functiondef(p.oid) like '%buyer_profile.role=''customer''%'
      and pg_get_functiondef(p.oid) like '%buyer_profile.is_active=true%'
      and pg_get_functiondef(p.oid) like '%pr.amount_minor=o.total_minor%'
      and pg_get_functiondef(p.oid) like '%pr.currency=o.currency%'
      and pg_get_functiondef(p.oid) like '%p.delivery_type=''digital_file''%'
  ) then raise exception 'Digital download entitlement is not revalidated against active buyer, item-level settled refunds, and retained listing state'; end if;


  if not has_function_privilege('authenticated','public.can_read_digital_product_file(text)','EXECUTE')
     or has_function_privilege('anon','public.can_read_digital_product_file(text)','EXECUTE')
     or not exists (
       select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
       where n.nspname='public' and p.proname='can_read_digital_product_file'
         and p.prosecdef
         and exists(select 1 from unnest(coalesce(p.proconfig,array[]::text[])) s(setting) where s.setting like 'search_path=%')
         and pg_get_functiondef(p.oid) like '%join public.payment_records pr%'
         and pg_get_functiondef(p.oid) like '%pr.status in (''verified'',''partially_refunded'')%'
         and pg_get_functiondef(p.oid) like '%not public.order_item_has_settled_refund(oi.id)%'
         and pg_get_functiondef(p.oid) like '%p.status=''published''%'
         and pg_get_functiondef(p.oid) like '%p.status=''archived''%'
         and pg_get_functiondef(p.oid) like '%seller_profile.role=''seller''%'
         and pg_get_functiondef(p.oid) like '%buyer_profile.role=''customer''%'
       and pg_get_functiondef(p.oid) like '%buyer_profile.is_active=true%'
     ) then
    raise exception 'Scoped Storage entitlement helper is missing, unsafe, or has incorrect grants';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname='takiyah_private_read'
      and qual like '%can_read_digital_product_file%'
  ) then
    raise exception 'Private Storage buyer policy does not call the scoped entitlement helper';
  end if;


  -- Global SECURITY DEFINER boundary: every public function must pin search_path,
  -- anon must have no effective EXECUTE (including inherited PUBLIC grants), and
  -- the reviewed authenticated RPC surface includes the new seller service-event writer (15 total).
  if exists (
    select 1
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and p.prosecdef
       and not exists (
         select 1
           from unnest(coalesce(p.proconfig,array[]::text[])) s(setting)
          where s.setting like 'search_path=%'
       )
  ) then
    raise exception 'A public SECURITY DEFINER function is missing a fixed search_path';
  end if;

  if exists (
    select 1
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and p.prosecdef
       and has_function_privilege('anon',p.oid,'EXECUTE')
  ) then
    raise exception 'A public SECURITY DEFINER function is executable by anon/PUBLIC';
  end if;

  select count(*) into v_count
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public'
     and p.prosecdef
     and has_function_privilege('authenticated',p.oid,'EXECUTE');
  if v_count <> 15 then
    raise exception 'Expected exactly 15 reviewed authenticated SECURITY DEFINER RPCs; found %',v_count;
  end if;

  if not has_function_privilege('authenticated',
       'public.seller_record_service_event(uuid,text,text,text)','EXECUTE')
     or has_function_privilege('anon',
       'public.seller_record_service_event(uuid,text,text,text)','EXECUTE')
     or not exists (
       select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
       where n.nspname='public' and p.proname='seller_record_service_event'
         and p.prosecdef
         and pg_get_functiondef(p.oid) like '%v_item.seller_id<>v_actor%'
         and pg_get_functiondef(p.oid) like '%refund_requests%'
         and pg_get_functiondef(p.oid) like '%v_item.delivery_type_snapshot<>''service''%'
     ) then
    raise exception 'Seller service-event RPC authorization, item ownership, or refund lock guard is missing';
  end if;

  if not has_function_privilege('service_role',
       'public.record_digital_access_grant(uuid,text,text)','EXECUTE')
     or has_function_privilege('authenticated',
       'public.record_digital_access_grant(uuid,text,text)','EXECUTE')
     or has_function_privilege('anon',
       'public.record_digital_access_grant(uuid,text,text)','EXECUTE') then
    raise exception 'Digital access grant writer must remain trusted-backend-only';
  end if;

  if not has_function_privilege('service_role',
       'public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE')
     or has_function_privilege('authenticated',
       'public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE')
     or has_function_privilege('anon',
       'public.record_verified_order_payment(uuid,text,text,bigint,bigint,text)','EXECUTE') then
    raise exception 'Trusted payment posting RPC must be service_role-only';
  end if;


  -- Public views run with the view owner's privileges by default and can
  -- bypass underlying table RLS. Require SECURITY INVOKER on every view
  -- readable by browser roles; materialized views cannot enforce RLS, so
  -- keep them inaccessible to anon/authenticated.
  if exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid=c.relnamespace
     where n.nspname='public'
       and c.relkind='v'
       and (has_table_privilege('anon',c.oid,'SELECT')
         or has_table_privilege('authenticated',c.oid,'SELECT'))
       and not coalesce(c.reloptions,array[]::text[]) @> array['security_invoker=true']::text[]
  ) then
    raise exception 'An API-accessible public view is missing security_invoker=true';
  end if;

  if exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid=c.relnamespace
     where n.nspname='public'
       and c.relkind='m'
       and (has_table_privilege('anon',c.oid,'SELECT')
         or has_table_privilege('authenticated',c.oid,'SELECT'))
  ) then
    raise exception 'A public materialized view is directly readable by browser roles; expose only reviewed alternatives';
  end if;

end $$;

select 'TakiyaHub database security assertions passed' as release_gate_result;
