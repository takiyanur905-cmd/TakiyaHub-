-- Forward-only tightening of the product-file MIME allowlist.
-- The preceding 20261221230544 migration is already applied on Live and must remain immutable.
-- This migration preserves bucket privacy and the 50 MiB limit; it never deletes Storage objects.

begin;

do $$
declare
  v_bucket_count integer;
begin
  select count(*) into v_bucket_count
    from storage.buckets
   where id='takiya-product-files'
     and public=false
     and file_size_limit=52428800;
  if v_bucket_count<>1 then
    raise exception 'Expected exactly one private 50 MiB product-file bucket';
  end if;

  if exists (
    select 1
      from public.product_files
     where mime_type is null
        or mime_type <> all(array[
          'application/pdf',
          'text/plain',
          'text/csv',
          'image/jpeg',
          'image/png',
          'image/webp',
          'audio/mpeg',
          'audio/mp4',
          'video/mp4'
        ]::text[])
  ) then
    raise exception 'Existing product_files metadata contains a MIME type outside the new allowlist; review records before tightening';
  end if;

  if exists (
    select 1
      from storage.objects
     where bucket_id='takiya-product-files'
       and coalesce(metadata->>'mimetype','') <> all(array[
         'application/pdf',
         'text/plain',
         'text/csv',
         'image/jpeg',
         'image/png',
         'image/webp',
         'audio/mpeg',
         'audio/mp4',
         'video/mp4'
       ]::text[])
  ) then
    raise exception 'Existing product Storage objects contain a MIME type outside the new allowlist; review objects before tightening';
  end if;

  update storage.buckets
     set allowed_mime_types=array[
       'application/pdf',
       'text/plain',
       'text/csv',
       'image/jpeg',
       'image/png',
       'image/webp',
       'audio/mpeg',
       'audio/mp4',
       'video/mp4'
     ]::text[]
   where id='takiya-product-files'
     and public=false
     and file_size_limit=52428800;

  get diagnostics v_bucket_count = row_count;
  if v_bucket_count<>1 then
    raise exception 'Expected exactly one private product-file bucket update';
  end if;
end $$;

alter table public.product_files
  drop constraint if exists product_files_mime_type_allowlist;

alter table public.product_files
  add constraint product_files_mime_type_allowlist
  check (mime_type = any(array[
    'application/pdf',
    'text/plain',
    'text/csv',
    'image/jpeg',
    'image/png',
    'image/webp',
    'audio/mpeg',
    'audio/mp4',
    'video/mp4'
  ]::text[]))
  not valid;

alter table public.product_files
  validate constraint product_files_mime_type_allowlist;

commit;
