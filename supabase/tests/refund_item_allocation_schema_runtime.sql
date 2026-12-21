-- Disposable PostgreSQL assertions for item-level refund allocation schema.
-- This validates the fail-closed schema contract, not request/completion RPCs.
do $$
declare
  v_rls boolean;
  v_trigger boolean;
begin
  if to_regclass('public.refund_request_items') is null then
    raise exception 'refund_request_items table is missing';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='refund_request_items'
      and column_name='order_item_id' and is_nullable='NO'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='refund_request_items'
      and column_name='seller_id' and is_nullable='NO'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='refund_request_items'
      and column_name='delivery_type_snapshot' and is_nullable='NO'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='refund_request_items'
      and column_name='eligibility_class' and is_nullable='NO'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='refund_request_items'
      and column_name='amount_minor' and is_nullable='NO'
  ) then
    raise exception 'required immutable item/seller/delivery/eligibility/amount allocation fields are missing';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid='public.refund_request_items'::regclass
      and conname='refund_request_items_delivery_type_check'
  ) or not exists (
    select 1 from pg_constraint
    where conrelid='public.refund_request_items'::regclass
      and conname='refund_request_items_eligibility_class_check'
  ) then
    raise exception 'delivery-type or eligibility-class snapshot constraints are missing';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid='public.refund_request_items'::regclass
      and contype='u'
      and pg_get_constraintdef(oid) like '%refund_request_id, order_item_id%'
  ) then
    raise exception 'duplicate item allocation per refund request is not prevented';
  end if;

  if not exists (
    select 1 from pg_indexes
    where schemaname='public'
      and tablename='refund_request_items'
      and indexname='refund_request_items_one_item_per_request_idx'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
      and indexdef ilike '%(refund_request_id)%'
  ) then
    raise exception 'one-product-per-refund-request database invariant is missing';
  end if;

  select relrowsecurity into v_rls
  from pg_class where oid='public.refund_request_items'::regclass;
  if v_rls is distinct from true then
    raise exception 'refund item allocation RLS is not enabled';
  end if;

  if has_table_privilege('anon','public.refund_request_items','select')
     or has_table_privilege('anon','public.refund_request_items','insert')
     or has_table_privilege('authenticated','public.refund_request_items','insert')
     or has_table_privilege('authenticated','public.refund_request_items','update')
     or has_table_privilege('authenticated','public.refund_request_items','delete') then
    raise exception 'browser/anon role has an unexpected refund allocation table privilege';
  end if;

  select exists (
    select 1 from pg_trigger
    where tgrelid='public.refund_request_items'::regclass
      and tgname='refund_request_items_immutable'
      and not tgisinternal
  ) into v_trigger;
  if not v_trigger then
    raise exception 'append-only allocation mutation guard is missing';
  end if;

  if has_function_privilege('authenticated',
       'public.guard_refund_request_item_immutable()','execute')
     or has_function_privilege('anon',
       'public.guard_refund_request_item_immutable()','execute') then
    raise exception 'browser role can execute internal allocation guard';
  end if;
end
$$;

select 'item-level refund allocation schema assertions passed' as result;
