-- PRODUCT FILE STORAGE HARDENING — REVIEW DRAFT ONLY.
-- Apply only to disposable PostgreSQL/Supabase Storage test schema.
-- Do not apply to Live without separate approval and file-type policy review.
-- Upload/download remains disabled in the frontend pending content-signature validation.

begin;

do $$
declare v_bucket_count integer;
begin
  update storage.buckets
     set public=false,
         file_size_limit=52428800,
         allowed_mime_types=array[
           'application/pdf',
           'application/zip',
           'application/epub+zip',
           'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
           'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
           'application/vnd.openxmlformats-officedocument.presentationml.presentation',
           'text/plain',
           'text/csv',
           'image/jpeg',
           'image/png',
           'image/webp',
           'audio/mpeg',
           'audio/mp4',
           'video/mp4'
         ]::text[]
   where id='takiya-product-files' and public=false;
  get diagnostics v_bucket_count = row_count;
  if v_bucket_count<>1 then
    raise exception 'Expected exactly one existing private product-file bucket';
  end if;
end $$;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conrelid='public.product_files'::regclass
       and conname='product_files_mime_type_allowlist'
  ) then
    alter table public.product_files
      add constraint product_files_mime_type_allowlist
      check (mime_type = any(array[
        'application/pdf',
        'application/zip',
        'application/epub+zip',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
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
  end if;
end $$;

alter table public.product_files
  validate constraint product_files_mime_type_allowlist;

commit;
