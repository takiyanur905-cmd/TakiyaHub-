-- DIGITAL PRODUCT LISTING APPROVAL MUST VERIFY THE REAL PRIVATE STORAGE OBJECT.
-- Forward-only canonical migration. Test in disposable CI; do not apply to Live
-- without the separately required approval and hosted Storage verification.

begin;

create or replace function public.review_product_listing(
  p_product_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_delivery text;
  v_seller_id uuid;
  v_seller_active boolean;
  v_file public.product_files%rowtype;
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

  select delivery_type,seller_id
    into v_delivery,v_seller_id
  from public.products
  where id=p_product_id and status='pending_review'
  for update;
  if not found then
    raise exception 'Pending listing not found';
  end if;

  -- Serialize moderation with authoritative seller deactivation.
  select (role='seller' and is_active=true) into v_seller_active
  from public.profiles where id=v_seller_id for share;
  if p_approve and v_seller_active is distinct from true then
    raise exception 'Only an active approved seller can publish a listing';
  end if;

  if p_approve and v_delivery='digital_file' then
    select * into v_file
    from public.product_files
    where product_id=p_product_id
    for update;

    if not found
       or v_file.bucket_id <> 'takiya-product-files'
       or v_file.uploaded_by <> v_seller_id
       or v_file.object_path is null
       or (storage.foldername(v_file.object_path))[1] <> p_product_id::text
       or not exists (
         select 1
         from storage.objects o
         where o.bucket_id='takiya-product-files'
           and o.name=v_file.object_path
           and (storage.foldername(o.name))[1]=p_product_id::text
           -- Storage's persisted object metadata must agree with the listing row.
           -- MIME is still not proof of file contents; byte-signature inspection
           -- remains a separate trusted-server release requirement.
           and coalesce(o.metadata ->> 'mimetype','')=v_file.mime_type
           and case
                 when coalesce(o.metadata ->> 'size','') ~ '^[0-9]+
    end if;
  end if;

  update public.products
     set status=case when p_approve then 'published'::public.listing_status
                     else 'rejected'::public.listing_status end,
         rejection_note=case when p_approve then null else nullif(trim(p_note),'') end,
         published_at=case when p_approve then now() else null end,
         updated_at=now()
   where id=p_product_id;
end $$;

revoke all on function public.review_product_listing(uuid,boolean,text)
  from public,anon;
grant execute on function public.review_product_listing(uuid,boolean,text)
  to authenticated;

commit;

                 then (o.metadata ->> 'size')::bigint=v_file.byte_size
                 else false
               end
       ) then
      raise exception 'Required private product file is missing or metadata does not match its listing';
    end if;
  end if;

  update public.products
     set status=case when p_approve then 'published'::public.listing_status
                     else 'rejected'::public.listing_status end,
         rejection_note=case when p_approve then null else nullif(trim(p_note),'') end,
         published_at=case when p_approve then now() else null end,
         updated_at=now()
   where id=p_product_id;
end $$;

revoke all on function public.review_product_listing(uuid,boolean,text)
  from public,anon;
grant execute on function public.review_product_listing(uuid,boolean,text)
  to authenticated;

commit;
