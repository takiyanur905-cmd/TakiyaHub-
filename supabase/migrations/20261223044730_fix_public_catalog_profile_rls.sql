-- Public catalogue reads must not query profiles directly.
-- Anonymous clients intentionally have no SELECT privilege on profiles.
-- Published listing visibility is controlled by the listing status; authenticated
-- sellers/admins additionally retain access to their own/admin-managed rows.
drop policy if exists products_public_read on public.products;

create policy products_public_read_public
on public.products
for select
to anon
using (status = 'published'::public.listing_status);

create policy products_authenticated_read
on public.products
for select
to authenticated
using (
  status = 'published'::public.listing_status
  or seller_id = (select auth.uid())
  or (select public.is_admin())
);
