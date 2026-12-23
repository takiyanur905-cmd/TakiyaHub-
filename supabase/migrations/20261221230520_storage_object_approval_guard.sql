-- TakiyaHub digital delivery integrity guard.
-- A metadata row alone is not proof that a deliverable exists in private Storage.
-- Apply after migrations 001-006.
create or replace function public.review_product_listing(
  p_product_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_delivery text;
  v_seller_id uuid;
  v_seller_active boolean;
  v_file_path text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_note is not null and length(trim(p_note)) > 500 then
    raise exception 'Review note must be 500 characters or fewer';
  end if;
  if not p_approve and length(trim(coalesce(p_note,''))) < 5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;

  select delivery_type,seller_id into v_delivery,v_seller_id
  from public.products
  where id=p_product_id and status='pending_review'
  for update;
  if not found then raise exception 'Pending listing not found'; end if;

  select (role='seller' and is_active=true) into v_seller_active
  from public.profiles where id=v_seller_id;
  if p_approve and v_seller_active is distinct from true then
    raise exception 'Only an active approved seller can publish a listing';
  end if;

  if p_approve and v_delivery='digital_file' then
    select f.object_path into v_file_path
    from public.product_files f
    join storage.objects o
      on o.bucket_id=f.bucket_id and o.name=f.object_path
    where f.product_id=p_product_id
      and f.uploaded_by=v_seller_id
      and f.bucket_id='takiya-product-files'
      and f.object_path like p_product_id::text || '/%'
    limit 1;

    if v_file_path is null then
      raise exception 'A real private Storage object must exist before digital listing approval';
    end if;
  end if;

  update public.products
    set status=case when p_approve then 'published'::public.listing_status else 'rejected'::public.listing_status end,
        rejection_note=case when p_approve then null else p_note end,
        published_at=case when p_approve then now() else null end,
        updated_at=now()
    where id=p_product_id;
end $$;

revoke all on function public.review_product_listing(uuid,boolean,text) from public,anon;
grant execute on function public.review_product_listing(uuid,boolean,text) to authenticated;
