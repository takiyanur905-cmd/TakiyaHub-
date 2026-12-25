\set ON_ERROR_STOP on
-- Product Storage object RLS tests. Disposable PostgreSQL/Supabase-catalog CI only.
-- This tests database authorization predicates, not hosted Storage API/signature validation.

insert into auth.users(id,raw_user_meta_data) values
 ('11000000-0000-0000-0000-000000000004','{"display_name":"Storage Seller A"}'),
 ('11000000-0000-0000-0000-000000000005','{"display_name":"Storage Seller B"}'),
 ('21000000-0000-0000-0000-000000000004','{"display_name":"Storage Customer B"}'),
 ('21000000-0000-0000-0000-000000000006','{"display_name":"Storage Customer A"}');

update public.profiles set role='seller'::public.account_role
 where id in ('11000000-0000-0000-0000-000000000004','11000000-0000-0000-0000-000000000005');

insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values
 ('72000000-0000-0000-0000-000000000041','11000000-0000-0000-0000-000000000004',
  'Storage Seller A digital','storage-seller-a-digital','Storage test A summary',
  'Storage test A description','test',2000,'BDT','digital_file','pending_review'),
 ('72000000-0000-0000-0000-000000000042','11000000-0000-0000-0000-000000000005',
  'Storage Seller B digital','storage-seller-b-digital','Storage test B summary',
  'Storage test B description','test',3000,'BDT','digital_file','pending_review');

-- Supabase Storage normally grants these operations to authenticated; mirror those
-- platform table grants so the disposable database exercises the actual RLS policies.
grant select,insert,update,delete on storage.objects to authenticated;

-- Seller A uploads only into Seller A's draft product folder.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000004',false);
insert into storage.objects(id,bucket_id,name,metadata) values
 ('51000000-0000-0000-0000-000000000041','takiya-product-files',
  '72000000-0000-0000-0000-000000000041/storage-a.pdf',
  '{"mimetype":"application/pdf","size":1024}'::jsonb);
insert into public.product_files(
 product_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values (
 '72000000-0000-0000-0000-000000000041',
 '72000000-0000-0000-0000-000000000041/storage-a.pdf',
 'storage-a.pdf','application/pdf',1024,'11000000-0000-0000-0000-000000000004'
);
do $cross_owner_upload$
begin
 begin
  insert into storage.objects(bucket_id,name) values(
   'takiya-product-files','72000000-0000-0000-0000-000000000042/forged-by-a.pdf'
  );
  raise exception 'Seller A uploaded into Seller B product folder';
 exception when others then
  if sqlerrm='Seller A uploaded into Seller B product folder' then raise; end if;
  if sqlstate not in ('42501','P0001') then raise; end if;
 end;
end $cross_owner_upload$;
reset role;

-- Seller B uploads their own object and cannot inspect Seller A's object.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000005',false);
insert into storage.objects(id,bucket_id,name,metadata) values
 ('51000000-0000-0000-0000-000000000042','takiya-product-files',
  '72000000-0000-0000-0000-000000000042/storage-b.pdf',
  '{"mimetype":"application/pdf","size":1024}'::jsonb);
insert into public.product_files(
 product_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values (
 '72000000-0000-0000-0000-000000000042',
 '72000000-0000-0000-0000-000000000042/storage-b.pdf',
 'storage-b.pdf','application/pdf',1024,'11000000-0000-0000-0000-000000000005'
);
do $seller_b_isolation$
begin
 if (select count(*) from storage.objects where bucket_id='takiya-product-files')<>1 then
  raise exception 'Seller B can see another seller product object';
 end if;
end $seller_b_isolation$;
reset role;

-- Admin approval must fail closed if metadata survives but the real object is gone.
delete from storage.objects
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $missing_product_object$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000042',true,'Must reject missing object'
  );
  raise exception 'Admin approved digital listing after its Storage object was deleted';
 exception when others then
  if sqlerrm='Admin approved digital listing after its Storage object was deleted' then raise; end if;
  if sqlerrm not like '%Required private product file is missing%' then raise; end if;
 end;
end $missing_product_object$;
reset role;

insert into storage.objects(id,bucket_id,name,metadata) values
 ('51000000-0000-0000-0000-000000000043','takiya-product-files',
  '72000000-0000-0000-0000-000000000042/storage-b.pdf',
  '{"mimetype":"application/pdf","size":1024}'::jsonb);

-- Change catalog metadata as the disposable database owner, then verify that
-- the authenticated Admin approval RPC rejects each mismatch.
update storage.objects
   set metadata='{"mimetype":"application/pdf","size":2048}'::jsonb
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $metadata_size_mismatch$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000042',true,'Reject mismatched size'
  );
  raise exception 'Admin approved a product whose stored size mismatched product_files';
 exception when others then
  if sqlerrm='Admin approved a product whose stored size mismatched product_files' then raise; end if;
  if sqlerrm not like '%metadata does not match%' then raise; end if;
 end;
end $metadata_size_mismatch$;
reset role;

update storage.objects
   set metadata='{"mimetype":"application/octet-stream","size":1024}'::jsonb
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $metadata_mime_mismatch$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000042',true,'Reject mismatched MIME'
  );
  raise exception 'Admin approved a product whose stored MIME mismatched product_files';
 exception when others then
  if sqlerrm='Admin approved a product whose stored MIME mismatched product_files' then raise; end if;
  if sqlerrm not like '%metadata does not match%' then raise; end if;
 end;
end $metadata_mime_mismatch$;
reset role;

-- Malformed size metadata must also fail closed instead of casting or approving.
update storage.objects
   set metadata='{"mimetype":"application/pdf","size":"1024 bytes"}'::jsonb
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $metadata_malformed_size$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000042',true,'Reject malformed size'
  );
  raise exception 'Admin approved a product with malformed Storage size metadata';
 exception when others then
  if sqlerrm='Admin approved a product with malformed Storage size metadata' then raise; end if;
  if sqlerrm not like '%metadata does not match%' then raise; end if;
 end;
end $metadata_malformed_size$;
reset role;

-- Missing size metadata must fail closed independently of MIME validation.
update storage.objects
   set metadata='{"mimetype":"application/pdf"}'::jsonb
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $metadata_missing_size$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000042',true,'Reject missing size'
  );
  raise exception 'Admin approved a product with missing Storage size metadata';
 exception when others then
  if sqlerrm='Admin approved a product with missing Storage size metadata' then raise; end if;
  if sqlerrm not like '%metadata does not match%' then raise; end if;
 end;
end $metadata_missing_size$;
reset role;

-- Missing MIME metadata must fail closed as well.
update storage.objects
   set metadata='{"size":1024}'::jsonb
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
do $metadata_missing_mime$
begin
 begin
  perform public.review_product_listing(
   '72000000-0000-0000-0000-000000000042',true,'Reject missing MIME'
  );
  raise exception 'Admin approved a product with missing Storage MIME metadata';
 exception when others then
  if sqlerrm='Admin approved a product with missing Storage MIME metadata' then raise; end if;
  if sqlerrm not like '%metadata does not match%' then raise; end if;
 end;
end $metadata_missing_mime$;
reset role;

update storage.objects
   set metadata='{"mimetype":"application/pdf","size":1024}'::jsonb
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000042/storage-b.pdf';
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.review_product_listing('72000000-0000-0000-0000-000000000041',true,'Storage object verified');
select public.review_product_listing('72000000-0000-0000-0000-000000000042',true,'Storage object verified');
reset role;

-- Customer A orders and pays for Seller A's digital product using the trusted
-- service-role payment RPC in this disposable database only.
create temporary table storage_test_order(order_id uuid not null);
grant select,insert on storage_test_order to authenticated,service_role;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000006',false);
insert into storage_test_order select public.create_order(
 '[{"product_id":"72000000-0000-0000-0000-000000000041","quantity":1}]'::jsonb
);
reset role;
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 (select order_id from storage_test_order),
 'test-provider','STORAGE-ENTITLEMENT-0001',2000,2000,'BDT'
);
reset role;

-- Only the paying customer receives the digital object entitlement.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000006',false);
do $buyer_entitlement$
begin
 if (select count(*) from storage.objects where bucket_id='takiya-product-files')<>1 then
  raise exception 'Storage entitlement diagnostic: visible_objects=%, purchased_predicate=%, purchased_rpc_rows=%',
   (select count(*) from storage.objects where bucket_id='takiya-product-files'),
   public.can_read_digital_product_file('72000000-0000-0000-0000-000000000041'),
   (select count(*) from public.get_entitled_product_file('72000000-0000-0000-0000-000000000041'));
 end if;
 if not exists(select 1 from public.get_entitled_product_file('72000000-0000-0000-0000-000000000041')) then
  raise exception 'Entitled customer cannot resolve the purchased private product file';
 end if;
 begin
  perform * from public.get_entitled_product_file('72000000-0000-0000-0000-000000000042');
  raise exception 'Customer received an unpurchased product file entitlement';
 exception when others then
  if sqlerrm='Customer received an unpurchased product file entitlement' then raise; end if;
  if sqlerrm not like '%No paid entitlement or file available%' then raise; end if;
 end;
end $buyer_entitlement$;
reset role;

-- Disabled buyers must immediately lose both the Storage policy predicate
-- and the direct entitlement RPC, even when a verified historical purchase exists.
update public.profiles
   set is_active=false
 where id='21000000-0000-0000-0000-000000000001';

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $inactive_buyer_entitlement$
begin
 if public.can_read_digital_product_file('72000000-0000-0000-0000-000000000041') then
  raise exception 'Disabled buyer retained Storage entitlement predicate';
 end if;
 if (select count(*) from storage.objects where bucket_id='takiya-product-files')<>0 then
  raise exception 'Disabled buyer can still read private product Storage object';
 end if;
 begin
  perform * from public.get_entitled_product_file('72000000-0000-0000-0000-000000000041');
  raise exception 'Disabled buyer resolved a historical digital file entitlement';
 exception when others then
  if sqlerrm='Disabled buyer resolved a historical digital file entitlement' then raise; end if;
  if sqlerrm not like '%Active customer account required%' then raise; end if;
 end;
end $inactive_buyer_entitlement$;
reset role;

update public.profiles
   set is_active=true
 where id='21000000-0000-0000-0000-000000000001';

-- Reactivating the same buyer restores the already-paid entitlement.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $reactivated_buyer_entitlement$
begin
 if not public.can_read_digital_product_file('72000000-0000-0000-0000-000000000041') then
  raise exception 'Reactivated buyer lost historical paid entitlement';
 end if;
 if (select count(*) from storage.objects where bucket_id='takiya-product-files')<>1 then
  raise exception 'Reactivated buyer cannot read their entitled private file';
 end if;
end $reactivated_buyer_entitlement$;
reset role;

-- A different customer has no access to either seller's private object.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000004',false);
do $unentitled_customer$
begin
 if (select count(*) from storage.objects where bucket_id='takiya-product-files')<>0 then
  raise exception 'Unentitled customer can read a private digital product object';
 end if;
end $unentitled_customer$;
reset role;

do $$ begin
 if has_table_privilege('anon','storage.objects','select')
    or has_table_privilege('anon','storage.objects','insert') then
  raise exception 'Anonymous role has direct Storage object access';
 end if;
end $$;


-- A published listing is not editable: seller deletion must remain blocked.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000004',false);
delete from storage.objects
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000041/storage-a.pdf';
reset role;
do $published_delete_blocked$
begin
 if not exists(select 1 from storage.objects
   where bucket_id='takiya-product-files'
     and name='72000000-0000-0000-0000-000000000041/storage-a.pdf') then
  raise exception 'Seller deleted a file from a published product';
 end if;
end $published_delete_blocked$;

-- Simulate the listing returning to an editable state using the fixture owner.
-- This is test setup only; production sellers cannot directly change listing status.
set role postgres;
update public.products
   set status='pending_review'
 where id='72000000-0000-0000-0000-000000000041';
reset role;

-- Seller B cannot delete Seller A's private object; Seller A can remove their own.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000005',false);
delete from storage.objects
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000041/storage-a.pdf';
reset role;
do $cross_owner_delete$
begin
 if not exists(select 1 from storage.objects
   where bucket_id='takiya-product-files'
     and name='72000000-0000-0000-0000-000000000041/storage-a.pdf') then
  raise exception 'Seller B deleted Seller A product file';
 end if;
end $cross_owner_delete$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000004',false);
delete from storage.objects
 where bucket_id='takiya-product-files'
   and name='72000000-0000-0000-0000-000000000041/storage-a.pdf';
reset role;
do $owner_delete$
begin
 if exists(select 1 from storage.objects
   where bucket_id='takiya-product-files'
     and name='72000000-0000-0000-0000-000000000041/storage-a.pdf') then
  raise exception 'Seller could not delete their own private product file';
 end if;
end $owner_delete$;

select 'Product Storage seller ownership, upload/delete, buyer entitlement and cross-user isolation tests passed' as result;
