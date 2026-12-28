-- Restore seller/admin visibility for private product files without granting
-- buyers direct Storage SELECT. Buyer downloads must use the Edge Function,
-- which checks caller-scoped paid entitlement and records an access grant
-- before returning a 60-second signed URL.

-- Retire the legacy one-argument buyer predicate from browser roles. The
-- refund-aware two-argument predicate remains a separate draft and is not
-- enabled by this migration.
do $revoke$
begin
  if to_regprocedure('public.can_read_digital_product_file(text)') is not null then
    execute 'revoke all on function public.can_read_digital_product_file(text) from public, anon, authenticated, service_role';
  end if;
end $revoke$;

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
  )
);
