-- Prevent new orphaned Storage objects from being attached to listings
-- after the seller submits a digital product for Admin review.
-- Apply only after isolated Release Gate validation; never run manually on Live.
begin;

-- PostgreSQL permissive policies are OR-combined. Tighten every seller upload
-- policy, not just the legacy policy, so no broader pending_review path remains.
drop policy if exists takiyah_private_seller_upload on storage.objects;
create policy takiyah_private_seller_upload on storage.objects
for insert to authenticated
with check (
  bucket_id='takiya-product-files'
  and (storage.foldername(name))[1] is not null
  and exists (
    select 1 from public.products p
    join public.profiles seller_profile on seller_profile.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.delivery_type='digital_file'
      and p.status in ('draft','rejected')
      and seller_profile.role='seller'
      and seller_profile.is_active=true
  )
);

-- Match deletion to the same editable states. The immutable-object trigger
-- remains an independent defense for any submitted/published digital listing.
drop policy if exists takiyah_private_seller_delete on storage.objects;
create policy takiyah_private_seller_delete on storage.objects
for delete to authenticated
using (
  bucket_id='takiya-product-files'
  and (storage.foldername(name))[1] is not null
  and exists (
    select 1 from public.products p
    join public.profiles seller_profile on seller_profile.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.delivery_type='digital_file'
      and p.status in ('draft','rejected')
      and seller_profile.role='seller'
      and seller_profile.is_active=true
  )
);

commit;
