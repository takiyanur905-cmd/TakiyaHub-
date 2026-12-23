
create or replace function public.get_entitled_product_file(p_product_id uuid)
returns table(bucket_id text, object_path text, original_name text, mime_type text, byte_size bigint)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles buyer_profile
    where buyer_profile.id=auth.uid() and buyer_profile.role='customer' and buyer_profile.is_active=true) then
    raise exception 'Active customer account required';
  end if;
  return query
  select f.bucket_id,f.object_path,f.original_name,f.mime_type,f.byte_size
  from public.product_files f
  join public.products p on p.id=f.product_id
  join public.profiles seller_profile on seller_profile.id=p.seller_id
  where f.product_id=p_product_id
    and p.delivery_type='digital_file'
    and (
      p.status='published'
      or (p.status='archived' and exists(
        select 1 from public.account_lifecycle_requests alr
         where alr.user_id=p.seller_id and alr.request_type='deletion'
           and alr.status in ('processing','completed')
      ))
    )
    and seller_profile.role='seller'
    and exists(
      select 1
      from public.orders o
      join public.order_items oi on oi.order_id=o.id
      join public.payment_records pr on pr.order_id=o.id
      where o.customer_id=auth.uid()
        and o.status in ('paid','processing','completed')
        and pr.status in ('verified','partially_refunded')
        and not public.order_item_has_settled_refund(oi.id)
        and pr.amount_minor=o.total_minor
        and pr.currency=o.currency
        and oi.product_id=p_product_id
    );
  if not found then raise exception 'No paid entitlement or file available'; end if;
end $function$;
