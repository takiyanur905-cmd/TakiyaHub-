-- Idempotent customer checkout for approved digital products.
-- No payment provider or payment status is assumed by this order-creation step.
alter table public.orders
  add column if not exists checkout_key uuid;

create unique index if not exists orders_customer_checkout_key_uidx
  on public.orders(customer_id, checkout_key)
  where checkout_key is not null;

create or replace function public.create_digital_product_order(
  p_product_id uuid,
  p_checkout_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_customer uuid;
  v_seller uuid;
  v_price bigint;
  v_order_id uuid;
  v_existing_product text;
  v_feature_enabled boolean;
begin
  v_customer := auth.uid();
  if v_customer is null then
    raise exception 'authentication required';
  end if;
  if p_product_id is null or p_checkout_key is null then
    raise exception 'product and checkout key are required';
  end if;

  select enabled into v_feature_enabled
  from public.feature_catalog
  where feature_key = 'digital_products';
  if coalesce(v_feature_enabled, false) is not true then
    raise exception 'digital products marketplace is not enabled';
  end if;

  select seller_id, price_paisa
    into v_seller, v_price
  from public.digital_products
  where id = p_product_id and status = 'published'
  for share;

  if not found then
    raise exception 'published product not found';
  end if;
  if v_seller = v_customer then
    raise exception 'self-purchase is not allowed';
  end if;
  if v_price <= 0 then
    raise exception 'zero-price products are not supported by paid checkout';
  end if;

  insert into public.orders(
    order_number, customer_id, seller_id, feature_key, status, currency,
    subtotal_paisa, commission_paisa, total_paisa, metadata, checkout_key
  )
  values(
    'TH-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
    v_customer, v_seller, 'digital_products', 'awaiting_payment', 'BDT',
    v_price, 0, v_price,
    jsonb_build_object('product_id', p_product_id, 'product_version',
      (select version from public.digital_products where id = p_product_id)),
    p_checkout_key
  )
  on conflict (customer_id, checkout_key) where checkout_key is not null
  do nothing
  returning id into v_order_id;

  if v_order_id is not null then
    return v_order_id;
  end if;

  select id, metadata->>'product_id'
    into v_order_id, v_existing_product
  from public.orders
  where customer_id = v_customer and checkout_key = p_checkout_key;

  if v_order_id is null or v_existing_product is distinct from p_product_id::text then
    raise exception 'checkout key already used for another request';
  end if;

  return v_order_id;
end;
$function$;

revoke all on function public.create_digital_product_order(uuid,uuid) from public, anon;
grant execute on function public.create_digital_product_order(uuid,uuid) to authenticated;
