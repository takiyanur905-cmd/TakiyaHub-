-- Safe customer catalog: expose product metadata only, never private storage paths.
create or replace function public.list_published_digital_products()
returns table(
  id uuid,
  title text,
  description text,
  price_paisa bigint,
  seller_id uuid,
  version integer,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $function$
  select dp.id, dp.title, dp.description, dp.price_paisa, dp.seller_id, dp.version, dp.created_at
  from public.digital_products dp
  where dp.status = 'published'
    and exists (
      select 1 from public.feature_catalog fc
      where fc.feature_key = 'digital_products' and fc.enabled = true
    )
  order by dp.created_at desc
  limit 100;
$function$;

revoke all on function public.list_published_digital_products() from public, anon;
grant execute on function public.list_published_digital_products() to authenticated;
