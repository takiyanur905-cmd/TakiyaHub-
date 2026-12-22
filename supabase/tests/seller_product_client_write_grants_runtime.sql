\set ON_ERROR_STOP on
-- Runtime privilege contract for Migration 018.
-- Runs only on the disposable full-schema PostgreSQL CI database.

do $$
begin
  if has_table_privilege('authenticated','public.products','INSERT')
     or has_table_privilege('authenticated','public.products','UPDATE')
     or has_table_privilege('anon','public.products','INSERT')
     or has_table_privilege('anon','public.products','UPDATE') then
    raise exception 'browser roles must not retain table-wide product write privileges';
  end if;

  if not has_column_privilege('authenticated','public.products','seller_id','INSERT')
     or not has_column_privilege('authenticated','public.products','title','INSERT')
     or not has_column_privilege('authenticated','public.products','slug','INSERT')
     or not has_column_privilege('authenticated','public.products','summary','INSERT')
     or not has_column_privilege('authenticated','public.products','description','INSERT')
     or not has_column_privilege('authenticated','public.products','category','INSERT')
     or not has_column_privilege('authenticated','public.products','price_minor','INSERT')
     or not has_column_privilege('authenticated','public.products','delivery_type','INSERT')
     or not has_column_privilege('authenticated','public.products','status','INSERT') then
    raise exception 'seller product insert column grants are incomplete';
  end if;

  if has_column_privilege('authenticated','public.products','currency','INSERT')
     or has_column_privilege('authenticated','public.products','rejection_note','INSERT')
     or has_column_privilege('authenticated','public.products','published_at','INSERT')
     or has_column_privilege('authenticated','public.products','created_at','INSERT')
     or has_column_privilege('authenticated','public.products','updated_at','INSERT') then
    raise exception 'seller insert can set protected product columns';
  end if;

  if not has_column_privilege('authenticated','public.products','title','UPDATE')
     or not has_column_privilege('authenticated','public.products','slug','UPDATE')
     or not has_column_privilege('authenticated','public.products','summary','UPDATE')
     or not has_column_privilege('authenticated','public.products','description','UPDATE')
     or not has_column_privilege('authenticated','public.products','category','UPDATE')
     or not has_column_privilege('authenticated','public.products','price_minor','UPDATE')
     or not has_column_privilege('authenticated','public.products','status','UPDATE') then
    raise exception 'seller product update column grants are incomplete';
  end if;

  if has_column_privilege('authenticated','public.products','seller_id','UPDATE')
     or has_column_privilege('authenticated','public.products','currency','UPDATE')
     or has_column_privilege('authenticated','public.products','rejection_note','UPDATE')
     or has_column_privilege('authenticated','public.products','published_at','UPDATE')
     or has_column_privilege('authenticated','public.products','created_at','UPDATE')
     or has_column_privilege('authenticated','public.products','updated_at','UPDATE') then
    raise exception 'seller update can modify protected product columns';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='products'
      and policyname='products_seller_insert' and cmd='INSERT'
  ) or not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='products'
      and policyname='products_seller_update' and cmd='UPDATE'
  ) then
    raise exception 'seller product write RLS policies are missing';
  end if;
end $$;

select 'Migration 018 seller product column-grant contract passed' as result;
