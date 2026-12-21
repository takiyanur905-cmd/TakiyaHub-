-- Draft-only trusted content-validation gate for digital product files.
-- Apply only to disposable PostgreSQL/Supabase CI. Never apply to Live without approval.
begin;

create table if not exists public.product_file_content_validations (
  product_id uuid primary key references public.product_files(product_id) on delete cascade,
  object_path text not null,
  detected_mime_type text not null,
  byte_size bigint not null check (byte_size between 1 and 52428800),
  sha256_hex text not null check (sha256_hex ~ '^[0-9a-f]{64} timestamptz not null default now()
);
alter table public.product_file_content_validations enable row level security;
revoke all on public.product_file_content_validations from public, anon, authenticated;
grant select,insert,update,delete on public.product_file_content_validations to service_role;

create or replace function public.record_product_file_content_validation(
  p_product_id uuid,
  p_object_path text,
  p_detected_mime_type text,
  p_byte_size bigint,
  p_sha256_hex text,
  p_storage_updated_at timestamptz
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted service role required';
  end if;
  if p_product_id is null or p_object_path is null
     or p_detected_mime_type is null or p_byte_size is null
     or p_sha256_hex is null or p_sha256_hex !~ '^[0-9a-f]{64}
    raise exception 'Invalid content validation evidence';
  end if;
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
      and o.updated_at=p_storage_updated_at
  ) then
    raise exception 'Validation evidence does not match current private Storage object and metadata';
  end if;
  insert into public.product_file_content_validations(
    product_id,object_path,detected_mime_type,byte_size,sha256_hex,storage_updated_at,validated_at
  ) values (
    p_product_id,p_object_path,p_detected_mime_type,p_byte_size,p_sha256_hex,p_storage_updated_at,now()
  )
  on conflict(product_id) do update set
    object_path=excluded.object_path,
    detected_mime_type=excluded.detected_mime_type,
    byte_size=excluded.byte_size,
    sha256_hex=excluded.sha256_hex,
    storage_updated_at=excluded.storage_updated_at,
    validated_at=excluded.validated_at;
end $$;
revoke all on function public.record_product_file_content_validation(uuid,text,text,bigint,text,timestamptz) from public,anon,authenticated;
grant execute on function public.record_product_file_content_validation(uuid,text,text,bigint,text) to service_role;

create or replace function public.enforce_product_file_content_validation()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status='published' and new.delivery_type='digital_file' then
    if not exists (
      select 1
      from public.product_files f
      join public.product_file_content_validations v
        on v.product_id=f.product_id
       and v.object_path=f.object_path
       and v.detected_mime_type=f.mime_type
       and v.byte_size=f.byte_size
       and v.storage_updated_at=o.updated_at
      join storage.objects o
        on o.bucket_id=f.bucket_id and o.name=f.object_path
      where f.product_id=new.id
        and f.bucket_id='takiya-product-files'
        and o.metadata->>'mimetype'=v.detected_mime_type
        and o.metadata->>'size'=v.byte_size::text
    ) then
      raise exception 'Trusted file-content validation is required before digital listing publication';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists products_require_content_validation on public.products;
create trigger products_require_content_validation
before insert or update of status,delivery_type on public.products
for each row execute function public.enforce_product_file_content_validation();

-- Once submitted for review, the seller cannot replace or delete the object or
-- its metadata between trusted validation and Admin approval. Rejected/draft
-- listings remain editable and must be revalidated after replacement.
drop policy if exists product_files_seller_update on public.product_files;
create policy product_files_seller_update on public.product_files
for update to authenticated using (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
) with check (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
  and object_path like product_id::text || '/%'
);

drop policy if exists takiyah_private_update on storage.objects;
create policy takiyah_private_update on storage.objects
for update to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
) with check (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

drop policy if exists takiyah_private_delete on storage.objects;
create policy takiyah_private_delete on storage.objects
for delete to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

commit;
),
  storage_updated_at timestamptz not null,
  validated_at timestamptz not null default now()
);
alter table public.product_file_content_validations enable row level security;
revoke all on public.product_file_content_validations from public, anon, authenticated;
grant select,insert,update,delete on public.product_file_content_validations to service_role;

create or replace function public.record_product_file_content_validation(
  p_product_id uuid,
  p_object_path text,
  p_detected_mime_type text,
  p_byte_size bigint,
  p_sha256_hex text
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted service role required';
  end if;
  if p_product_id is null or p_object_path is null
     or p_detected_mime_type is null or p_byte_size is null
     or p_sha256_hex is null or p_sha256_hex !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid content validation evidence';
  end if;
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
  ) then
    raise exception 'Validation evidence does not match current private Storage object and metadata';
  end if;
  insert into public.product_file_content_validations(
    product_id,object_path,detected_mime_type,byte_size,sha256_hex,validated_at
  ) values (
    p_product_id,p_object_path,p_detected_mime_type,p_byte_size,p_sha256_hex,now()
  )
  on conflict(product_id) do update set
    object_path=excluded.object_path,
    detected_mime_type=excluded.detected_mime_type,
    byte_size=excluded.byte_size,
    sha256_hex=excluded.sha256_hex,
    validated_at=excluded.validated_at;
end $$;
revoke all on function public.record_product_file_content_validation(uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.record_product_file_content_validation(uuid,text,text,bigint,text) to service_role;

create or replace function public.enforce_product_file_content_validation()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status='published' and new.delivery_type='digital_file' then
    if not exists (
      select 1
      from public.product_files f
      join public.product_file_content_validations v
        on v.product_id=f.product_id
       and v.object_path=f.object_path
       and v.detected_mime_type=f.mime_type
       and v.byte_size=f.byte_size
      join storage.objects o
        on o.bucket_id=f.bucket_id and o.name=f.object_path
      where f.product_id=new.id
        and f.bucket_id='takiya-product-files'
        and o.metadata->>'mimetype'=v.detected_mime_type
        and o.metadata->>'size'=v.byte_size::text
    ) then
      raise exception 'Trusted file-content validation is required before digital listing publication';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists products_require_content_validation on public.products;
create trigger products_require_content_validation
before insert or update of status,delivery_type on public.products
for each row execute function public.enforce_product_file_content_validation();

-- Once submitted for review, the seller cannot replace or delete the object or
-- its metadata between trusted validation and Admin approval. Rejected/draft
-- listings remain editable and must be revalidated after replacement.
drop policy if exists product_files_seller_update on public.product_files;
create policy product_files_seller_update on public.product_files
for update to authenticated using (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
) with check (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
  and object_path like product_id::text || '/%'
);

drop policy if exists takiyah_private_update on storage.objects;
create policy takiyah_private_update on storage.objects
for update to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
) with check (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

drop policy if exists takiyah_private_delete on storage.objects;
create policy takiyah_private_delete on storage.objects
for delete to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

commit;

     or p_storage_updated_at is null then
    raise exception 'Invalid content validation evidence';
  end if;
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
  ) then
    raise exception 'Validation evidence does not match current private Storage object and metadata';
  end if;
  insert into public.product_file_content_validations(
    product_id,object_path,detected_mime_type,byte_size,sha256_hex,validated_at
  ) values (
    p_product_id,p_object_path,p_detected_mime_type,p_byte_size,p_sha256_hex,now()
  )
  on conflict(product_id) do update set
    object_path=excluded.object_path,
    detected_mime_type=excluded.detected_mime_type,
    byte_size=excluded.byte_size,
    sha256_hex=excluded.sha256_hex,
    validated_at=excluded.validated_at;
end $$;
revoke all on function public.record_product_file_content_validation(uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.record_product_file_content_validation(uuid,text,text,bigint,text) to service_role;

create or replace function public.enforce_product_file_content_validation()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status='published' and new.delivery_type='digital_file' then
    if not exists (
      select 1
      from public.product_files f
      join public.product_file_content_validations v
        on v.product_id=f.product_id
       and v.object_path=f.object_path
       and v.detected_mime_type=f.mime_type
       and v.byte_size=f.byte_size
      join storage.objects o
        on o.bucket_id=f.bucket_id and o.name=f.object_path
      where f.product_id=new.id
        and f.bucket_id='takiya-product-files'
        and o.metadata->>'mimetype'=v.detected_mime_type
        and o.metadata->>'size'=v.byte_size::text
    ) then
      raise exception 'Trusted file-content validation is required before digital listing publication';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists products_require_content_validation on public.products;
create trigger products_require_content_validation
before insert or update of status,delivery_type on public.products
for each row execute function public.enforce_product_file_content_validation();

-- Once submitted for review, the seller cannot replace or delete the object or
-- its metadata between trusted validation and Admin approval. Rejected/draft
-- listings remain editable and must be revalidated after replacement.
drop policy if exists product_files_seller_update on public.product_files;
create policy product_files_seller_update on public.product_files
for update to authenticated using (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
) with check (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
  and object_path like product_id::text || '/%'
);

drop policy if exists takiyah_private_update on storage.objects;
create policy takiyah_private_update on storage.objects
for update to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
) with check (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

drop policy if exists takiyah_private_delete on storage.objects;
create policy takiyah_private_delete on storage.objects
for delete to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

commit;
),
  storage_updated_at timestamptz not null,
  validated_at timestamptz not null default now()
);
alter table public.product_file_content_validations enable row level security;
revoke all on public.product_file_content_validations from public, anon, authenticated;
grant select,insert,update,delete on public.product_file_content_validations to service_role;

create or replace function public.record_product_file_content_validation(
  p_product_id uuid,
  p_object_path text,
  p_detected_mime_type text,
  p_byte_size bigint,
  p_sha256_hex text
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted service role required';
  end if;
  if p_product_id is null or p_object_path is null
     or p_detected_mime_type is null or p_byte_size is null
     or p_sha256_hex is null or p_sha256_hex !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid content validation evidence';
  end if;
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
  ) then
    raise exception 'Validation evidence does not match current private Storage object and metadata';
  end if;
  insert into public.product_file_content_validations(
    product_id,object_path,detected_mime_type,byte_size,sha256_hex,validated_at
  ) values (
    p_product_id,p_object_path,p_detected_mime_type,p_byte_size,p_sha256_hex,now()
  )
  on conflict(product_id) do update set
    object_path=excluded.object_path,
    detected_mime_type=excluded.detected_mime_type,
    byte_size=excluded.byte_size,
    sha256_hex=excluded.sha256_hex,
    validated_at=excluded.validated_at;
end $$;
revoke all on function public.record_product_file_content_validation(uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.record_product_file_content_validation(uuid,text,text,bigint,text) to service_role;

create or replace function public.enforce_product_file_content_validation()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status='published' and new.delivery_type='digital_file' then
    if not exists (
      select 1
      from public.product_files f
      join public.product_file_content_validations v
        on v.product_id=f.product_id
       and v.object_path=f.object_path
       and v.detected_mime_type=f.mime_type
       and v.byte_size=f.byte_size
      join storage.objects o
        on o.bucket_id=f.bucket_id and o.name=f.object_path
      where f.product_id=new.id
        and f.bucket_id='takiya-product-files'
        and o.metadata->>'mimetype'=v.detected_mime_type
        and o.metadata->>'size'=v.byte_size::text
    ) then
      raise exception 'Trusted file-content validation is required before digital listing publication';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists products_require_content_validation on public.products;
create trigger products_require_content_validation
before insert or update of status,delivery_type on public.products
for each row execute function public.enforce_product_file_content_validation();

-- Once submitted for review, the seller cannot replace or delete the object or
-- its metadata between trusted validation and Admin approval. Rejected/draft
-- listings remain editable and must be revalidated after replacement.
drop policy if exists product_files_seller_update on public.product_files;
create policy product_files_seller_update on public.product_files
for update to authenticated using (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
) with check (
  uploaded_by=(select auth.uid()) and exists(
    select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true
  )
  and object_path like product_id::text || '/%'
);

drop policy if exists takiyah_private_update on storage.objects;
create policy takiyah_private_update on storage.objects
for update to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
) with check (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

drop policy if exists takiyah_private_delete on storage.objects;
create policy takiyah_private_delete on storage.objects
for delete to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid())
      and p.status in ('draft','rejected')
      and s.role='seller' and s.is_active=true)
);

commit;
