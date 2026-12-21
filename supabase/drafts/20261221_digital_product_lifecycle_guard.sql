-- TakiyaHub digital product lifecycle guard
-- Draft only. Apply only after isolated PostgreSQL/Supabase migration-chain tests.
-- Depends on: digital_deliverables_storage_boundary.sql and the current marketplace schema.

begin;

-- Restrict the actual Storage upload path, not just the metadata row.
drop policy if exists takiyah_private_upload on storage.objects;
create policy takiyah_private_upload
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'takiya-product-files'
  and (storage.foldername(name))[2] = 'deliverables'
  and exists (
    select 1
      from public.products p
      join public.profiles s on s.id = p.seller_id
     where p.id::text = (storage.foldername(objects.name))[1]
       and p.seller_id = (select auth.uid())
       and p.delivery_type = 'digital_file'
       and p.status in ('draft','pending_review','rejected')
       and s.role = 'seller'
       and s.is_active = true
  )
);

-- Recreate review RPC with the same public signature and authorization contract.
-- A digital listing cannot be published unless its seller-owned metadata points
-- to an existing private object in the dedicated deliverables folder.
create or replace function public.review_product_listing(
  p_product_id uuid,
  p_approve boolean,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_delivery text;
  v_seller_id uuid;
  v_seller_active boolean;
  v_file_path text;
begin
  if not public.is_admin() then
    raise exception 'Admin permission required';
  end if;

  if p_note is not null and length(trim(p_note)) > 500 then
    raise exception 'Review note must be 500 characters or fewer';
  end if;

  if not p_approve and length(trim(coalesce(p_note,''))) < 5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;

  select delivery_type, seller_id
    into v_delivery, v_seller_id
    from public.products
   where id = p_product_id
     and status = 'pending_review'
   for update;

  if not found then
    raise exception 'Pending listing not found';
  end if;

  select (role = 'seller' and is_active = true)
    into v_seller_active
    from public.profiles
   where id = v_seller_id;

  if p_approve and v_seller_active is distinct from true then
    raise exception 'Only an active approved seller can publish a listing';
  end if;

  if p_approve and v_delivery = 'digital_file' then
    select f.object_path
      into v_file_path
      from public.product_files f
      join storage.objects o
        on o.bucket_id = f.bucket_id
       and o.name = f.object_path
     where f.product_id = p_product_id
       and f.uploaded_by = v_seller_id
       and f.bucket_id = 'takiya-product-files'
       and f.object_path like p_product_id::text || '/deliverables/%'
     limit 1;

    if v_file_path is null then
      raise exception 'A seller-owned private deliverable must exist before digital listing approval';
    end if;
  end if;

  update public.products
     set status = case
           when p_approve then 'published'::public.listing_status
           else 'rejected'::public.listing_status
         end,
         rejection_note = case when p_approve then null else p_note end,
         published_at = case when p_approve then now() else null end,
         updated_at = now()
   where id = p_product_id;
end
$function$;

-- Preserve the existing function grants; this draft does not broaden EXECUTE.
commit;

-- Isolated tests required (not executed here):
-- 1. Seller upload to <product>/deliverables/<file> succeeds for own editable listing.
-- 2. Upload to <product>/<file>, preview/, drafts/, another seller's product,
--    inactive seller, or published product is denied.
-- 3. Digital product approval without metadata is rejected.
-- 4. Approval with metadata but missing Storage object is rejected.
-- 5. Approval with another seller's metadata is rejected.
-- 6. Approval with a real seller-owned deliverables object succeeds.
-- 7. Non-digital product review behavior remains unchanged.
-- 8. Existing admin EXECUTE grants and function ACL are unchanged.
