-- Tighten the trusted content-validation JWT claim check.
-- Existing RPC ACL remains service_role-only; this closes NULL/absent-claim ambiguity.
begin;
create or replace function public.record_product_file_content_validation(
  p_product_id uuid,
  p_object_path text,
  p_detected_mime_type text,
  p_byte_size bigint,
  p_sha256_hex text,
  p_storage_object_id uuid,
  p_storage_object_updated_at timestamptz
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted service role required';
  end if;
  if p_product_id is null or p_object_path is null
     or p_detected_mime_type is null or p_byte_size is null
     or p_sha256_hex is null or p_sha256_hex !~ '^[0-9a-f]{64}$'
     or p_storage_object_id is null or p_storage_object_updated_at is null then
    raise exception 'Invalid content validation evidence';
  end if;
  -- Lock the Storage row through this transaction. A concurrent Storage update
  -- either commits first (and changes updated_at) or waits and then invalidates
  -- the evidence after this transaction commits.
  perform 1 from storage.objects o
   where o.bucket_id='takiya-product-files' and o.name=p_object_path
     and o.id=p_storage_object_id and o.updated_at=p_storage_object_updated_at
   for update;
  if not exists (
    select 1 from public.product_files f
    join storage.objects o
      on o.bucket_id=f.bucket_id and o.name=f.object_path
    where f.product_id=p_product_id
      and f.object_path=p_object_path
      and f.mime_type=p_detected_mime_type
      and f.byte_size=p_byte_size
      and f.bucket_id='takiya-product-files'
      and o.metadata->>'mimetype'=p_detected_mime_type
      and o.metadata->>'size'=p_byte_size::text
      and o.id=p_storage_object_id
      and o.updated_at=p_storage_object_updated_at
  ) then
    raise exception 'Validation evidence does not match current private Storage object and metadata';
  end if;
  insert into public.product_file_content_validations(
    product_id,object_path,detected_mime_type,byte_size,sha256_hex,storage_object_id,storage_object_updated_at,validated_at
  ) values (
    p_product_id,p_object_path,p_detected_mime_type,p_byte_size,p_sha256_hex,p_storage_object_id,p_storage_object_updated_at,now()
  )
  on conflict(product_id) do update set
    object_path=excluded.object_path,
    detected_mime_type=excluded.detected_mime_type,
    byte_size=excluded.byte_size,
    sha256_hex=excluded.sha256_hex,
    storage_object_id=excluded.storage_object_id,
    storage_object_updated_at=excluded.storage_object_updated_at,
    validated_at=excluded.validated_at;
end $$;
revoke all on function public.record_product_file_content_validation(uuid,text,text,bigint,text,uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.record_product_file_content_validation(uuid,text,text,bigint,text,uuid,timestamptz) to service_role;


commit;
