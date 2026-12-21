-- Compensation rollback for product Storage MIME allowlist.
-- Restore the original bucket metadata captured before migration:
-- private=true, file_size_limit=52428800, allowed_mime_types=NULL.
-- Do not make the bucket public or alter file size limit.

begin;
do $$
declare v_rows integer;
begin
  update storage.buckets
     set public=false,
         file_size_limit=52428800,
         allowed_mime_types=null
   where id='takiya-product-files';
  get diagnostics v_rows = row_count;
  if v_rows<>1 then raise exception 'Expected exactly one product bucket during rollback'; end if;
end $$;
alter table public.product_files
  drop constraint if exists product_files_mime_type_allowlist;
commit;
