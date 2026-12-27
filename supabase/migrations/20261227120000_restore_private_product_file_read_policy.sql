-- Restore the private product-file read policy removed from the active Storage policy set.
-- The entitlement predicate is SECURITY DEFINER and is intentionally callable only by authenticated users.
revoke all on function public.can_read_digital_product_file(text) from public, anon, service_role;
grant execute on function public.can_read_digital_product_file(text) to authenticated;

-- Sellers may inspect their own files; admins retain review access; buyers must pass
-- the existing refund-aware entitlement predicate. No bucket-wide or public read is granted.
drop policy if exists takiyah_private_read on storage.objects;
create policy takiyah_private_read on storage.objects
for select to authenticated using (
  bucket_id = 'takiya-product-files'
  and (
    exists (
      select 1 from public.products p
      where p.id::text = (storage.foldername(name))[1]
        and p.seller_id = (select auth.uid())
    )
    or public.is_admin()
    or public.can_read_digital_product_file((storage.foldername(name))[1])
  )
);
