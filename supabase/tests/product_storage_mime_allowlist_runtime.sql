\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Verifies bucket privacy, size and MIME allowlist.
do $$ begin
 if not exists (
   select 1 from storage.buckets
    where id='takiya-product-files'
      and public=false
      and file_size_limit=52428800
      and allowed_mime_types is not null
      and cardinality(allowed_mime_types)=9
      and allowed_mime_types @> array[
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
      and not ('application/zip'=any(allowed_mime_types))
      and not ('application/epub+zip'=any(allowed_mime_types))
      and not ('application/vnd.openxmlformats-officedocument.wordprocessingml.document'=any(allowed_mime_types))
      and not ('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'=any(allowed_mime_types))
      and not ('application/vnd.openxmlformats-officedocument.presentationml.presentation'=any(allowed_mime_types))
 ) then
   raise exception 'private product-file bucket MIME/size contract is not enforced';
 end if;
 if not exists (
   select 1 from pg_constraint
    where conrelid='public.product_files'::regclass
      and conname='product_files_mime_type_allowlist'
      and convalidated
 ) then
   raise exception 'product_files MIME metadata allowlist constraint is missing or unvalidated';
 end if;
end $$;

-- Allowed metadata MIME type succeeds.
insert into public.product_files(
 product_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values (
 '72000000-0000-0000-0000-000000000001',
 '72000000-0000-0000-0000-000000000001/test-pdf.pdf',
 'test-pdf.pdf','application/pdf',1024,
 '11000000-0000-0000-0000-000000000001'
);
delete from public.product_files
 where object_path='72000000-0000-0000-0000-000000000001/test-pdf.pdf';

-- Generic binary, HTML, ZIP, EPUB and Office metadata are rejected.
do $$ begin
 begin
  insert into public.product_files(
   product_id,object_path,original_name,mime_type,byte_size,uploaded_by
  ) values (
   '72000000-0000-0000-0000-000000000001',
   '72000000-0000-0000-0000-000000000001/unsafe.bin',
   'unsafe.bin','application/octet-stream',1024,
   '11000000-0000-0000-0000-000000000001'
  );
  raise exception 'generic binary MIME unexpectedly accepted';
 exception when check_violation then
  null;
 end;
 begin
  insert into public.product_files(
   product_id,object_path,original_name,mime_type,byte_size,uploaded_by
  ) values (
   '72000000-0000-0000-0000-000000000001',
   '72000000-0000-0000-0000-000000000001/unsafe.html',
   'unsafe.html','text/html',1024,
   '11000000-0000-0000-0000-000000000001'
  );
  raise exception 'HTML MIME unexpectedly accepted';
 exception when check_violation then
  null;
 end;
 begin
  insert into public.product_files(
   product_id,object_path,original_name,mime_type,byte_size,uploaded_by
  ) values (
   '72000000-0000-0000-0000-000000000001',
   '72000000-0000-0000-0000-000000000001/unsafe.zip',
   'unsafe.zip','application/zip',1024,
   '11000000-0000-0000-0000-000000000001'
  );
  raise exception 'ZIP MIME unexpectedly accepted';
 exception when check_violation then
  null;
 end;
 begin
  insert into public.product_files(
   product_id,object_path,original_name,mime_type,byte_size,uploaded_by
  ) values (
   '72000000-0000-0000-0000-000000000001',
   '72000000-0000-0000-0000-000000000001/unsafe.docx',
   'unsafe.docx','application/vnd.openxmlformats-officedocument.wordprocessingml.document',1024,
   '11000000-0000-0000-0000-000000000001'
  );
  raise exception 'Office MIME unexpectedly accepted';
 exception when check_violation then
  null;
 end;
end $$;

select 'private product-file MIME and size contract tests passed' as result;
