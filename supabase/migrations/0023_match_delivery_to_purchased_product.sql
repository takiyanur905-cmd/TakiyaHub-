-- Ensure a seller can only deliver the exact private file and version purchased.
create or replace function public.seller_deliver_digital_product(
  p_order_id uuid,
  p_product_id uuid,
  p_storage_object_path text,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.orders%rowtype;
  v_product public.digital_products%rowtype;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  if length(trim(coalesce(p_storage_object_path,''))) < 3
     or length(trim(coalesce(p_idempotency_key,''))) < 12 then
    raise exception 'invalid delivery data';
  end if;

  if (storage.foldername(p_storage_object_path))[1] <> auth.uid()::text then
    raise exception 'delivery file path must belong to the authenticated seller';
  end if;

  if not exists (
    select 1 from storage.objects so
    where so.bucket_id = 'digital-deliveries'
      and so.name = p_storage_object_path
      and so.owner_id = auth.uid()::text
  ) then
    raise exception 'uploaded delivery file not found or not owned by seller';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.seller_id <> auth.uid()
     or v_order.status not in ('paid','processing','fulfilled') then
    raise exception 'paid seller order required';
  end if;

  if v_order.feature_key <> 'digital_products'
     or coalesce(v_order.metadata->>'product_id','') <> p_product_id::text then
    raise exception 'product does not match digital product order';
  end if;

  select * into v_product from public.digital_products
  where id = p_product_id and seller_id = auth.uid() and status = 'published';
  if not found then raise exception 'published product not found'; end if;

  if v_product.file_object_path is distinct from p_storage_object_path then
    raise exception 'delivery file does not match the purchased product file';
  end if;
  if coalesce(v_order.metadata->>'product_version','') <> v_product.version::text then
    raise exception 'product version does not match the purchased order';
  end if;

  insert into public.digital_product_deliveries(
    order_id, product_id, customer_id, seller_id, storage_object_path, product_version
  )
  values(
    p_order_id, p_product_id, v_order.customer_id, auth.uid(),
    p_storage_object_path, v_product.version
  )
  on conflict(order_id, product_id) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from public.digital_product_deliveries
    where order_id = p_order_id and product_id = p_product_id;
  end if;

  update public.orders set status = 'fulfilled', updated_at = now() where id = p_order_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values(auth.uid(),'digital_product.delivered','order',p_order_id,
    jsonb_build_object('delivery_id',v_id,'idempotency_key',p_idempotency_key));

  return v_id;
end;
$function$;

revoke all on function public.seller_deliver_digital_product(uuid,uuid,text,text) from public, anon;
grant execute on function public.seller_deliver_digital_product(uuid,uuid,text,text) to authenticated;
