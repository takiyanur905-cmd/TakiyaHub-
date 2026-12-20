-- TakiyaHub automated database Release Gate assertions.
-- Run only after migrations 001-005 on a dedicated staging Supabase project.
-- This script fails loudly when required security boundaries are missing.
-- It does not replace real JWT role tests, payment provider tests or external review.

do $$
declare
  v_table text;
  v_routine text;
  v_bucket_public boolean;
begin
  foreach v_table in array array[
    'profiles','seller_applications','products','orders','order_items',
    'ledger_accounts','ledger_transactions','ledger_entries',
    'payment_records','product_files','order_status_events'
  ] loop
    if not exists (
      select 1
      from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and c.relrowsecurity=true
    ) then
      raise exception 'RLS missing or table absent: public.%',v_table;
    end if;
  end loop;

  select b.public into v_bucket_public
  from storage.buckets b where b.id='takiya-product-files';
  if not found or v_bucket_public is distinct from false then
    raise exception 'Digital product storage bucket is absent or public';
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

  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='payment_records' and column_name='currency'
  ) then
    raise exception 'Payment currency is not stored';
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
    'get_entitled_product_file','record_verified_order_payment',
    'capture_order_status_change','admin_advance_order','get_seller_order_items'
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

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='order_status_events'
      and policyname='order_status_events_admin_read'
  ) then
    raise exception 'Admin-only order status audit policy is missing';
  end if;
end $$;

select 'TakiyaHub database security assertions passed' as release_gate_result;
