-- Item-scoped digital access reservation.
-- A refund reservation blocks only the exact purchased order item; unrelated
-- paid digital items in the same order remain eligible.
-- Trusted backend only. Refund completion and delivery activation remain gated.
begin;
create or replace function public.record_digital_access_grant(
  p_order_item_id uuid,
  p_backend_request_id text,
  p_file_version_fingerprint text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $grant$
declare
  v_item public.order_items%rowtype;
  v_order public.orders%rowtype;
  v_order_id uuid;
  v_file public.product_files%rowtype;
  v_id uuid;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted backend role required';
  end if;
  if length(trim(coalesce(p_backend_request_id,''))) not between 8 and 200
     or length(trim(coalesce(p_file_version_fingerprint,''))) not between 8 and 200 then
    raise exception 'Trusted request and file version fingerprints are required';
  end if;

  -- The order row is the serialization point shared with refund requests.
  -- Do not lock payment after order: refund requests lock payment -> order.
  select order_id into v_order_id
    from public.order_items where id=p_order_item_id;
  if v_order_id is null then
    raise exception 'Digital order item not found';
  end if;
  select * into v_order from public.orders
   where id=v_order_id for update;
  if not found or v_order.status not in ('paid','processing','completed') then
    raise exception 'Paid digital order is required';
  end if;
  select * into v_item from public.order_items
   where id=p_order_item_id and order_id=v_order.id for update;
  if not found or v_item.delivery_type_snapshot<>'digital_file' then
    raise exception 'Digital order item not found or delivery type is unknown';
  end if;

  if not exists (
    select 1 from public.payment_records pr
     where pr.order_id=v_order.id
       and pr.status in ('verified','partially_refunded')
       and pr.amount_minor=v_order.total_minor
       and pr.currency=v_order.currency
  ) then
    raise exception 'Verified payment required';
  end if;

  -- Requested/approved/completed allocations reserve only their own line.
  -- Rejected allocations release the reservation.
  if exists (
    select 1
      from public.refund_request_items rri
      join public.refund_requests rr on rr.id=rri.refund_request_id
     where rri.order_item_id=v_item.id
       and rr.order_id=v_order.id
       and rr.customer_id=v_order.customer_id
       and rr.status in ('requested','approved','completed')
  ) or exists (
    -- Legacy amount-only requests without immutable item allocations cannot
    -- safely be attributed to one line, so retain whole-order fail-closed behavior.
    select 1
      from public.refund_requests rr
     where rr.order_id=v_order.id
       and rr.customer_id=v_order.customer_id
       and rr.status in ('requested','approved','completed')
       and not exists (
         select 1 from public.refund_request_items legacy_allocation
          where legacy_allocation.refund_request_id=rr.id
       )
  ) then
    raise exception 'Digital access is blocked while this item refund is reserved or under review';
  end if;

  select * into v_file from public.product_files
   where product_id=v_item.product_id;
  if not found
     or v_file.bucket_id<>'takiya-product-files'
     or v_file.object_path not like v_item.product_id::text || '/%'
     or length(trim(coalesce(v_file.original_name,'')))=0 then
    raise exception 'Private digital product file is unavailable';
  end if;

  insert into public.digital_access_grants(
    order_item_id,customer_id,product_id,file_object_path,
    file_version_fingerprint,backend_request_id
  ) values (
    v_item.id,v_order.customer_id,v_item.product_id,v_file.object_path,
    trim(p_file_version_fingerprint),trim(p_backend_request_id)
  ) returning id into v_id;
  return v_id;
end
$grant$;
revoke all on function public.record_digital_access_grant(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.record_digital_access_grant(uuid,text,text)
  to service_role;
commit;
