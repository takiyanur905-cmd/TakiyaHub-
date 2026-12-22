\set ON_ERROR_STOP on
-- Runs only against the disposable full-schema PostgreSQL CI database.
do $$
begin
  if has_table_privilege('anon','public.payment_records','select')\n     or has_table_privilege('authenticated','public.payment_records','insert')\n     or has_table_privilege('authenticated','public.payment_records','update')\n     or has_table_privilege('authenticated','public.payment_records','delete')\n     or not has_table_privilege('authenticated','public.payment_records','select') then\n    raise exception 'payment_records must be authenticated-read-only and never anonymous';\n  end if;\n  if has_table_privilege('anon','public.profiles','select')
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
     or has_table_privilege('anon','public.order_items','select') then
    raise exception 'anon can read private order records';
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
     or not (select relrowsecurity from pg_class where oid='public.product_files'::regclass) then
    raise exception 'RLS must remain enabled on every hardened table';
  end if;
end $$;
select 'client table privilege hardening runtime checks passed' as result;
