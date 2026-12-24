-- Harden seller-side reads of private product files.
-- Inactive or demoted sellers must not retain access to objects through Storage.
-- Preserve whichever current buyer-entitlement helper is present (base or refund-aware).
-- Apply only through the reviewed migration release process; never apply to Live from this PR.

drop policy if exists takiyah_private_read on storage.objects;

do $storage_read_policy$
declare
  v_buyer_predicate text;
begin
  if to_regprocedure('public.can_read_digital_product_file(text,text)') is not null then
    v_buyer_predicate := 'public.can_read_digital_product_file((storage.foldername(name))[1],name)';
  elsif to_regprocedure('public.can_read_digital_product_file(text)') is not null then
    v_buyer_predicate := 'public.can_read_digital_product_file((storage.foldername(name))[1])';
  else
    raise exception 'No supported private product-file entitlement helper exists';
  end if;

  execute format($policy$
    create policy takiyah_private_read on storage.objects
    for select to authenticated using (
      bucket_id='takiya-product-files'
      and (
        exists (
          select 1
          from public.products p
          join public.profiles seller_profile on seller_profile.id=p.seller_id
          where p.id::text=(storage.foldername(name))[1]
            and p.seller_id=(select auth.uid())
            and p.delivery_type='digital_file'
            and seller_profile.role='seller'
            and seller_profile.is_active=true
        )
        or public.is_admin()
        or %s
      )
    )
  $policy$, v_buyer_predicate);
end
$storage_read_policy$;
