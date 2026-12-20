-- TakiyaHub seller order visibility.
-- Sellers receive only their own line items and minimal order metadata.
-- Buyer phone/email and other sellers' line items are never returned.

create or replace function public.get_seller_order_items()
returns table(
  order_id uuid,
  order_number text,
  status public.order_status,
  product_id uuid,
  product_title text,
  quantity integer,
  line_total_minor bigint,
  ordered_at timestamptz
)
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(
    select 1 from public.profiles p
    where p.id=auth.uid() and p.role='seller' and p.is_active=true
  ) then raise exception 'Active seller account required'; end if;

  return query
  select o.id,o.order_number,o.status,oi.product_id,oi.product_title_snapshot,
         oi.quantity,oi.line_total_minor,o.created_at
  from public.order_items oi
  join public.orders o on o.id=oi.order_id
  where oi.seller_id=auth.uid()
  order by o.created_at desc
  limit 100;
end $$;

revoke all on function public.get_seller_order_items() from public,anon;
grant execute on function public.get_seller_order_items() to authenticated;
