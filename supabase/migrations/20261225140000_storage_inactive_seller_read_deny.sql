-- Revoke seller-side Storage reads when the seller account is inactive.
-- Buyer reads remain governed by the current paid-entitlement helper; Admin reads
-- remain available for moderation/support. This is a forward-only policy correction.
begin;

-- Reassert the scoped buyer entitlement helper before binding the Storage policy.
create or replace function public.can_read_digital_product_file(p_product_folder text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_product_id uuid;
begin
  if auth.uid() is null or p_product_folder is null then return false; end if;
  begin
    v_product_id := p_product_folder::uuid;
  exception when invalid_text_representation then
    return false;
  end;

  return exists(
    select 1
    from public.orders o
    join public.order_items oi on oi.order_id=o.id
    join public.payment_records pr on pr.order_id=o.id
    join public.products p on p.id=oi.product_id
    join public.profiles seller_profile on seller_profile.id=p.seller_id
    where o.customer_id=auth.uid()
      and o.status in ('paid','processing','completed')
      and pr.status='verified'
      and pr.amount_minor=o.total_minor
      and pr.currency=o.currency
      and p.id=v_product_id
      and p.delivery_type='digital_file'
      and p.status='published'
      and seller_profile.role='seller'
      and seller_profile.is_active=true
  );
end $$;
revoke all on function public.can_read_digital_product_file(text) from public,anon;
grant execute on function public.can_read_digital_product_file(text) to authenticated;

drop policy if exists takiyah_private_read on storage.objects;
create policy takiyah_private_read on storage.objects
for select to authenticated using (
  bucket_id='takiya-product-files'
  and (
    exists(
      select 1
      from public.products p
      join public.profiles seller_profile on seller_profile.id=p.seller_id
      where p.id::text=(storage.foldername(name))[1]
        and p.seller_id=(select auth.uid())
        and seller_profile.role='seller'
        and seller_profile.is_active=true
    )
    or public.is_admin()
    or public.can_read_digital_product_file((storage.foldername(name))[1])
  )
);

commit;
