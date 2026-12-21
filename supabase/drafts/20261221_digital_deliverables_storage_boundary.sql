-- TakiyaHub digital deliverables storage boundary
-- DRAFT ONLY. Do not apply to the live database until isolated policy tests pass.
--
-- Finding from primary DB policy inspection:
-- sellers can upload any object beneath product_id/, while the old buyer read
-- policy authorized the entire product_id folder. That could expose seller
-- drafts/previews/internal files to any buyer with a paid entitlement.
--
-- New canonical customer-download path:
--   <product_uuid>/deliverables/<random>-<safe_filename>
-- app.js upload path has been updated to use this layout.
-- Seller-owned/admin access remains unchanged; customer entitlement is limited
-- to the deliverables subfolder.

begin;

-- Existing metadata table has one row per product. Enforce its object path.
alter table public.product_files
  add constraint product_files_deliverables_path_check
  check (object_path like product_id::text || '/deliverables/%');

-- Rebuild seller metadata INSERT/UPDATE policies so metadata cannot point to
-- a preview/draft object outside the dedicated deliverables folder.
drop policy if exists product_files_seller_insert on public.product_files;
create policy product_files_seller_insert
on public.product_files for insert to authenticated
with check (
  uploaded_by = (select auth.uid())
  and object_path like product_id::text || '/deliverables/%'
  and exists (
    select 1
      from public.products p
      join public.profiles s on s.id = p.seller_id
     where p.id = product_files.product_id
       and p.seller_id = (select auth.uid())
       and p.delivery_type = 'digital_file'
       and p.status in ('draft','pending_review','rejected')
       and s.role = 'seller'
       and s.is_active = true
  )
);

drop policy if exists product_files_seller_update on public.product_files;
create policy product_files_seller_update
on public.product_files for update to authenticated
using (
  uploaded_by = (select auth.uid())
  and object_path like product_id::text || '/deliverables/%'
  and exists (
    select 1
      from public.products p
      join public.profiles s on s.id = p.seller_id
     where p.id = product_files.product_id
       and p.seller_id = (select auth.uid())
       and p.status in ('draft','pending_review','rejected')
       and s.role = 'seller'
       and s.is_active = true
  )
)
with check (
  uploaded_by = (select auth.uid())
  and object_path like product_id::text || '/deliverables/%'
  and exists (
    select 1
      from public.products p
      join public.profiles s on s.id = p.seller_id
     where p.id = product_files.product_id
       and p.seller_id = (select auth.uid())
       and p.status in ('draft','pending_review','rejected')
       and s.role = 'seller'
       and s.is_active = true
  )
);

-- Keep seller/admin visibility, but require customers to be inside
-- product_uuid/deliverables/ before checking line-aware purchase entitlement.
drop policy if exists takiyah_private_read on storage.objects;
create policy takiyah_private_read
on storage.objects for select to authenticated
using (
  bucket_id = 'takiya-product-files'
  and (
    exists (
      select 1
        from public.products p
       where p.id::text = (storage.foldername(name))[1]
         and p.seller_id = (select auth.uid())
    )
    or public.is_admin()
    or (
      (storage.foldername(name))[2] = 'deliverables'
      and public.can_read_digital_product_file((storage.foldername(name))[1])
    )
  )
);

commit;

-- REQUIRED isolated tests (not executed):
-- 1. Paid customer can read only product_uuid/deliverables/*.
-- 2. Same customer is denied product_uuid/preview/*, product_uuid/drafts/*,
--    and objects directly under product_uuid/.
-- 3. Unrelated customer is denied deliverables.
-- 4. Seller can still manage their own objects while product is editable.
-- 5. Admin can still inspect objects.
-- 6. Metadata insert/update outside deliverables is rejected by RLS and CHECK.
-- 7. get_entitled_product_file returns only deliverables metadata.
-- 8. Storage upload to the new app.js path succeeds in an isolated project.
-- 9. Existing product_files rows must be migrated before applying the CHECK.
--    Primary DB currently reports zero product_files metadata rows.
