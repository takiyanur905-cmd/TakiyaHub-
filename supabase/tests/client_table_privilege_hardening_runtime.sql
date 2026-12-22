\set ON_ERROR_STOP on
-- Runs only against the disposable full-schema PostgreSQL CI database.
do $$
begin
  if has_table_privilege('anon','public.payment_records','select')
     or has_table_privilege('anon','public.payment_records','insert')
     or has_table_privilege('anon','public.payment_records','update')
     or has_table_privilege('anon','public.payment_records','delete')
     or has_table_privilege('authenticated','public.payment_records','insert')
     or has_table_privilege('authenticated','public.payment_records','update')
     or has_table_privilege('authenticated','public.payment_records','delete')
     or not has_column_privilege('authenticated','public.payment_records','id','select')
     or not has_column_privilege('authenticated','public.payment_records','order_id','select')
     or not has_column_privilege('authenticated','public.payment_records','amount_minor','select')
     or not has_column_privilege('authenticated','public.payment_records','status','select')
     or not has_column_privilege('authenticated','public.payment_records','currency','select')
     or not has_column_privilege('authenticated','public.payment_records','created_at','select')
     or has_column_privilege('authenticated','public.payment_records','provider_reference','select') then
    raise exception 'payment_records client column grants are too broad or incomplete';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='payment_records'
      and policyname='payment_records_customer_read'
      and 'authenticated'=any(roles)
      and qual ilike '%customer_id%'
      and qual ilike '%auth.uid%'
  ) then
    raise exception 'customer-owned payment-record read policy is missing';
  end if;
  if has_table_privilege('anon','public.profiles','select')
     or has_table_privilege('anon','public.profiles','insert')
     or has_table_privilege('anon','public.profiles','update')
     or has_table_privilege('anon','public.profiles','delete') then
    raise exception 'anon retains profile table access';
  end if;
  if has_table_privilege('anon','public.seller_applications','select')
     or has_table_privilege('anon','public.seller_applications','insert')
     or has_table_privilege('anon','public.seller_applications','update')
     or has_table_privilege('anon','public.seller_applications','delete') then
    raise exception 'anon retains seller application access';
  end if;
  if has_table_privilege('anon','public.orders','select')
     or has_table_privilege('anon','public.orders','insert')
     or has_table_privilege('anon','public.orders','update')
     or has_table_privilege('anon','public.orders','delete')
     or has_table_privilege('anon','public.order_items','select')
     or has_table_privilege('anon','public.order_items','insert')
     or has_table_privilege('anon','public.order_items','update')
     or has_table_privilege('anon','public.order_items','delete') then
    raise exception 'anon retains order or order-item table privileges';
  end if;
  if has_table_privilege('anon','public.payment_records','insert')
     or has_table_privilege('anon','public.payment_records','update')
     or has_table_privilege('anon','public.payment_records','delete')
     or has_table_privilege('anon','public.product_files','select')
     or has_table_privilege('anon','public.product_files','insert')
     or has_table_privilege('anon','public.product_files','update')
     or has_table_privilege('anon','public.product_files','delete') then
    raise exception 'anon retains payment-record write or product-file access';
  end if;
  if has_table_privilege('authenticated','public.profiles','insert')
     or has_table_privilege('authenticated','public.profiles','delete')
     or has_table_privilege('authenticated','public.profiles','update') then
    raise exception 'authenticated retains broad profile write privilege';
  end if;
  if not has_column_privilege('authenticated','public.profiles','display_name','update')
     or not has_column_privilege('authenticated','public.profiles','phone','update') then
    raise exception 'profile self-service column grants are missing';
  end if;
  if has_table_privilege('authenticated','public.seller_applications','insert')
     or has_table_privilege('authenticated','public.seller_applications','update')
     or has_table_privilege('authenticated','public.seller_applications','delete') then
    raise exception 'authenticated can bypass seller application RPCs';
  end if;
  if has_table_privilege('authenticated','public.orders','insert')
     or has_table_privilege('authenticated','public.orders','update')
     or has_table_privilege('authenticated','public.orders','delete')
     or has_table_privilege('authenticated','public.order_items','insert')
     or has_table_privilege('authenticated','public.order_items','update')
     or has_table_privilege('authenticated','public.order_items','delete') then
    raise exception 'authenticated can bypass trusted order RPCs';
  end if;
  if not has_table_privilege('authenticated','public.product_files','select')
     or not has_table_privilege('authenticated','public.product_files','insert')
     or not has_table_privilege('authenticated','public.product_files','update')
     or has_table_privilege('authenticated','public.product_files','delete') then
    raise exception 'seller product-file metadata privileges are incomplete';
  end if;
  if not (select relrowsecurity from pg_class where oid='public.profiles'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.seller_applications'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.orders'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.order_items'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.payment_records'::regclass)
     or not (select relrowsecurity from pg_class where oid='public.product_files'::regclass) then
    raise exception 'RLS must remain enabled on every hardened table';
  end if;
end $$;
select 'client table privilege hardening runtime checks passed' as result;
