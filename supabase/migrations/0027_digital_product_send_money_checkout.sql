-- Extend the manual Send Money flow to digital-product orders.
-- Create a pending manual-review payment row idempotently with each digital checkout.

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

  if v_order_id is null then
    select id, metadata->>'product_id'
      into v_order_id, v_existing_product
    from public.orders
    where customer_id = v_customer and checkout_key = p_checkout_key;

    if v_order_id is null or v_existing_product is distinct from p_product_id::text then
      raise exception 'checkout key already used for another request';
    end if;
  end if;

  insert into public.payments(order_id,provider,idempotency_key,amount_paisa,status)
  select o.id,'manual_review','digital-product-order:' || o.id::text,o.total_paisa,'pending'
  from public.orders o
  where o.id = v_order_id
  on conflict (idempotency_key) do nothing;

  return v_order_id;
end;
$function$;

revoke all on function public.create_digital_product_order(uuid,uuid) from public, anon;
grant execute on function public.create_digital_product_order(uuid,uuid) to authenticated;

create or replace function public.submit_campaign_manual_payment(
  p_payment_id uuid,
  p_payment_method text,
  p_transaction_id text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_payment public.payments%rowtype;
  v_customer uuid;
  v_campaign_type text;
  v_feature_key text;
  v_method text := lower(trim(coalesce(p_payment_method,'')));
  v_transaction_id text := trim(coalesce(p_transaction_id,''));
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  if v_method not in ('bkash','rocket','nagad')
     or length(v_transaction_id) < 4
     or length(v_transaction_id) > 200 then
    raise exception 'valid payment method and transaction ID required';
  end if;

  select p.* into v_payment
  from public.payments p
  where p.id = p_payment_id
  for update;

  if not found then
    raise exception 'payment not found';
  end if;

  select o.customer_id, o.metadata->>'billable_type', o.feature_key
    into v_customer, v_campaign_type, v_feature_key
  from public.orders o
  where o.id = v_payment.order_id;

  if v_customer is distinct from auth.uid() then
    raise exception 'payment not found';
  end if;

  if v_feature_key <> 'digital_products'
     and v_campaign_type not in ('advertising','sponsored_promotion') then
    raise exception 'unsupported payment order';
  end if;

  if v_payment.provider <> 'manual_review' or v_payment.status <> 'pending' then
    raise exception 'payment is not awaiting evidence';
  end if;

  update public.payments
  set provider = 'manual_' || v_method,
      provider_reference = v_transaction_id,
      evidence_uri = 'manual-payment://' || v_method || '/transaction-submitted',
      status = 'submitted'
  where id = p_payment_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values (
    auth.uid(),
    case when v_feature_key = 'digital_products'
      then 'order.payment.manual_send_money_submitted'
      else 'campaign.payment.manual_send_money_submitted' end,
    'payment',
    p_payment_id,
    jsonb_build_object(
      'payment_method',v_method,
      'transaction_id',v_transaction_id,
      'feature_key',v_feature_key,
      'campaign_type',v_campaign_type
    )
  );
end;
$function$;

revoke all on function public.submit_campaign_manual_payment(uuid,text,text) from public, anon;
grant execute on function public.submit_campaign_manual_payment(uuid,text,text) to authenticated;
