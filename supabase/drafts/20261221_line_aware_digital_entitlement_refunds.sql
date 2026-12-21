-- TakiyaHub digital-file entitlement: line-aware completed-refund handling
-- DRAFT ONLY. Do not apply until refund schema/RPCs are runtime-tested.
-- Existing behavior requires payment_records.status='verified' at order level,
-- which removes every digital download after any partial refund.
-- New behavior permits partially_refunded payment records but denies access
-- only when the purchased order_item has been fully refunded cumulatively.
-- Partial monetary refunds below the original line total do not revoke access.
-- Fully refunded lines are denied even if other items in the order remain paid.

begin;

create or replace function public.can_read_digital_product_file(p_product_folder text)
returns boolean
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_product_id uuid;
begin
  if auth.uid() is null or p_product_folder is null then
    return false;
  end if;

  begin
    v_product_id := p_product_folder::uuid;
  exception when invalid_text_representation then
    return false;
  end;

  return exists (
    select 1
      from public.orders o
      join public.order_items oi on oi.order_id = o.id
      join public.payment_records pr on pr.order_id = o.id
      join public.products p on p.id = oi.product_id
      join public.profiles seller_profile on seller_profile.id = p.seller_id
     where o.customer_id = auth.uid()
       and o.status in ('paid','processing','completed')
       and pr.status in ('verified','partially_refunded')
       and pr.amount_minor = o.total_minor
       and pr.currency = o.currency
       and p.id = v_product_id
       and p.delivery_type = 'digital_file'
       and p.status = 'published'
       and seller_profile.role = 'seller'
       and seller_profile.is_active = true
       and not exists (
         select 1
           from public.refund_request_lines rl
           join public.refund_requests rr on rr.id = rl.refund_request_id
          where rl.order_item_id = oi.id
            and rr.status = 'completed'
          group by rl.order_item_id
         having sum(rl.gross_refund_minor) >= oi.line_total_minor
       )
  );
end
$function$;

create or replace function public.get_entitled_product_file(p_product_id uuid)
returns table(
  bucket_id text,
  object_path text,
  original_name text,
  mime_type text,
  byte_size bigint
)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  return query
  select f.bucket_id, f.object_path, f.original_name, f.mime_type, f.byte_size
    from public.product_files f
    join public.products p on p.id = f.product_id
    join public.profiles seller_profile on seller_profile.id = p.seller_id
   where f.product_id = p_product_id
     and f.object_path like p_product_id::text || '/deliverables/%'
     and p.delivery_type = 'digital_file'
     and p.status = 'published'
     and seller_profile.role = 'seller'
     and seller_profile.is_active = true
     and exists (
       select 1
         from public.orders o
         join public.order_items oi on oi.order_id = o.id
         join public.payment_records pr on pr.order_id = o.id
        where o.customer_id = auth.uid()
          and o.status in ('paid','processing','completed')
          and pr.status in ('verified','partially_refunded')
          and pr.amount_minor = o.total_minor
          and pr.currency = o.currency
          and oi.product_id = p_product_id
          and not exists (
            select 1
              from public.refund_request_lines rl
              join public.refund_requests rr on rr.id = rl.refund_request_id
             where rl.order_item_id = oi.id
               and rr.status = 'completed'
             group by rl.order_item_id
            having sum(rl.gross_refund_minor) >= oi.line_total_minor
          )
     );

  if not found then
    raise exception 'No active paid entitlement or file available';
  end if;
end
$function$;

-- Preserve the existing authenticated RPC contract. These functions remain
-- SECURITY DEFINER with an empty search_path; do not broaden grants here.
-- Storage buyer-read policy must additionally require the second path segment to be 'deliverables'.
-- The companion storage-policy draft enforces that path boundary. The RPC also returns
-- only metadata rows whose object_path is inside the deliverables folder.

commit;

-- REQUIRED TEST MATRIX (not executed):
-- A. No refund: customer retains access to purchased digital product.
-- B. Requested/approved/processing refund: access remains until actual completion.
-- C. Completed partial refund below line_total_minor: that line retains access.
-- D. Completed full refund for product A in a multi-product order: A denied,
--    product B remains accessible if its own line is not fully refunded.
-- E. Full refund for all lines: no digital item remains accessible.
-- F. Payment status partially_refunded does not itself revoke every item.
-- G. A different customer, unpaid order, inactive seller, unpublished product,
--    wrong delivery type, or unverified payment has no access.
-- H. Two order_items for the same product: access remains if at least one
--    purchased line for that product is still not fully refunded.
-- I. Confirm the product folder contains no seller drafts/previews/internal
--    objects; folder-level Storage authorization otherwise exposes all objects
--    under that product UUID to an entitled buyer.
-- J. If quantity > 1, current schema treats a line as one all-or-none entitlement.
--    Add refunded-quantity tracking before supporting partial-quantity downloads.
