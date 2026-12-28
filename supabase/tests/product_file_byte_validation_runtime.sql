\set ON_ERROR_STOP on
-- Disposable full-schema PostgreSQL test. Exercises trusted evidence and fail-closed publication.
begin;
insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values (
 '72000000-0000-0000-0000-000000000043',
 '11000000-0000-0000-0000-000000000004',
 'Content validation gate','content-validation-gate','Test summary',
 'Test description','test',1000,'BDT','digital_file','pending_review'
);
insert into storage.objects(id,bucket_id,name,metadata) values (
 '51000000-0000-0000-0000-000000000044','takiya-product-files',
 '72000000-0000-0000-0000-000000000043/content.pdf',
 '{"mimetype":"application/pdf","size":1024}'::jsonb
);
insert into public.product_files(
 product_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values (
 '72000000-0000-0000-0000-000000000043',
 '72000000-0000-0000-0000-000000000043/content.pdf',
 'content.pdf','application/pdf',1024,
 '11000000-0000-0000-0000-000000000004'
);

select id as storage_object_id, updated_at as storage_object_updated_at from storage.objects
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000043/content.pdf' \gset

-- Submitted files are immutable while awaiting review, preventing a post-validation replacement race.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000004',false);
do $block$
declare n integer;
begin
 begin
  update storage.objects set metadata='{"mimetype":"application/pdf","size":2048}'::jsonb
   where bucket_id='takiya-product-files'
     and name='72000000-0000-0000-0000-000000000043/content.pdf';
  get diagnostics n = row_count;
  if n<>0 then raise exception 'Seller changed a submitted Storage object during review'; end if;
 exception when raise_exception then
  if sqlerrm='Seller changed a submitted Storage object during review' then raise; end if;
  if position('immutable' in sqlerrm)=0 then raise; end if;
 end;
 update public.product_files set byte_size=2048
  where product_id='72000000-0000-0000-0000-000000000043';
 get diagnostics n = row_count;
 if n<>0 then raise exception 'Seller changed submitted file metadata during review'; end if;
 begin
  delete from storage.objects
   where bucket_id='takiya-product-files'
     and name='72000000-0000-0000-0000-000000000043/content.pdf';
  get diagnostics n = row_count;
  if n<>0 then raise exception 'Seller deleted a submitted Storage object during review'; end if;
 exception when raise_exception then
  if sqlerrm='Seller deleted a submitted Storage object during review' then raise; end if;
  if position('immutable' in sqlerrm)=0 then raise; end if;
 end;
end $block$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000043',true,'Must require byte validation'
  );
  raise exception 'Digital listing published without trusted byte validation';
 exception when others then
  if sqlerrm='Digital listing published without trusted byte validation' then raise; end if;
  if sqlerrm not like '%Trusted file-content validation is required%' then raise; end if;
 end;
end $$;
reset role;

-- Authenticated users cannot register trusted evidence.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
do $$
begin
 begin
  perform public.record_product_file_content_validation(
   '72000000-0000-0000-0000-000000000043',
   '72000000-0000-0000-0000-000000000043/content.pdf',
   'application/pdf',1024,repeat('a',64),
   '51000000-0000-0000-0000-000000000045'::uuid, null
  );
  raise exception 'Authenticated user forged trusted content validation';
 exception when others then
  if sqlerrm='Authenticated user forged trusted content validation' then raise; end if;
  if sqlerrm not like '%permission denied%' and sqlerrm not like '%Trusted service role required%' then raise; end if;
 end;
end $$;
reset role;

set role service_role;
select set_config('request.jwt.claim.role','',false);
do $missing_role$
begin
 begin
  perform public.record_product_file_content_validation(
   '72000000-0000-0000-0000-000000000043',
   '72000000-0000-0000-0000-000000000043/content.pdf',
   'application/pdf',1024,repeat('a',64),
   '51000000-0000-0000-0000-000000000044'::uuid, now()
  );
  raise exception 'Content validation accepted a missing JWT role claim';
 exception when others then
  if sqlerrm='Content validation accepted a missing JWT role claim' then raise; end if;
  if sqlerrm not like '%Trusted service role required%' then raise; end if;
 end;
end $missing_role$;
select set_config('request.jwt.claim.role','service_role',false);
do $$declare
 v_storage_object_id uuid;
 v_storage_object_updated_at timestamptz;
begin
 select id,updated_at into v_storage_object_id,v_storage_object_updated_at
  from storage.objects
  where bucket_id='takiya-product-files'
    and name='72000000-0000-0000-0000-000000000043/content.pdf';
 begin
  perform public.record_product_file_content_validation(
   '72000000-0000-0000-0000-000000000043',
   '72000000-0000-0000-0000-000000000043/content.pdf',
   'application/pdf',1024,repeat('a',64),v_storage_object_id,v_storage_object_updated_at - interval '1 day'
  );
  raise exception 'Stale Storage object update timestamp accepted';
 exception when others then
  if sqlerrm='Stale Storage object update timestamp accepted' then raise; end if;
  if sqlerrm not like '%does not match current private Storage object%' then raise; end if;
 end;
end $$;
select public.record_product_file_content_validation(
 '72000000-0000-0000-0000-000000000043',
 '72000000-0000-0000-0000-000000000043/content.pdf',
 'application/pdf',1024,repeat('a',64),
 :'storage_object_id'::uuid, :'storage_object_updated_at'::timestamptz
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.review_product_listing(
 '72000000-0000-0000-0000-000000000043',true,'Trusted byte validation passed'
);
reset role;

-- Admin rejects the listing; only then can the seller replace the file.
update public.products set status='rejected' where id='72000000-0000-0000-0000-000000000043';

-- Even an in-place update preserving object UUID and MIME/size must invalidate evidence.
update storage.objects
 set metadata=metadata
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000043/content.pdf';
do $$
begin
 if exists(select 1 from public.product_file_content_validations
   where product_id='72000000-0000-0000-0000-000000000043') then
   raise exception 'In-place Storage mutation retained stale byte validation evidence';
 end if;
end $$;
do $$
begin
 begin
  update public.products set status='pending_review'
   where id='72000000-0000-0000-0000-000000000043';
  update public.products set status='published'
   where id='72000000-0000-0000-0000-000000000043';
  raise exception 'Same-path Storage replacement retained stale validation';
 exception when others then
  if sqlerrm='Same-path Storage replacement retained stale validation' then raise; end if;
  if sqlerrm not like '%Trusted file-content validation is required%' then raise; end if;
 end;
end $$;

-- Replacing the object path invalidates the old validation evidence.
update public.product_files
 set object_path='72000000-0000-0000-0000-000000000043/replaced.pdf',
     original_name='replaced.pdf'
 where product_id='72000000-0000-0000-0000-000000000043';
do $$
begin
 begin
  update public.products set status='pending_review'
   where id='72000000-0000-0000-0000-000000000043';
  update public.products set status='published'
   where id='72000000-0000-0000-0000-000000000043';
  raise exception 'Published listing accepted stale validation evidence';
 exception when others then
  if sqlerrm='Published listing accepted stale validation evidence' then raise; end if;
  if sqlerrm not like '%Trusted file-content validation is required%' then raise; end if;
 end;
end $$;

rollback;
select 'trusted product-file byte-validation release gate tests passed' as result;
