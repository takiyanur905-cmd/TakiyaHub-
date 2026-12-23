\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Simulates authenticated JWT subjects against the
-- Canonical migrations including the forward-only live-object approval guard.
-- No draft overlay, live users, uploads, or Supabase project are touched.
\ir ../migrations/20261221230546_seller_application_live_object_guard.sql

insert into auth.users(id,raw_user_meta_data) values
 ('31000000-0000-0000-0000-000000000001','{"display_name":"Seller Evidence A"}'),
 ('31000000-0000-0000-0000-000000000002','{"display_name":"Seller Evidence B"}'),
 ('32000000-0000-0000-0000-000000000001','{"display_name":"Evidence Admin"}');

update public.profiles
   set role='admin'::public.account_role
 where id='32000000-0000-0000-0000-000000000001';

insert into public.seller_applications(
  id,user_id,legal_name,shop_name,description,contact_phone,status,
  business_identifier_type,business_identifier_number
) values
 ('41000000-0000-0000-0000-000000000001','31000000-0000-0000-0000-000000000001',
  'Seller A Legal','Seller A Shop','A valid business description for seller A.','01700000001','pending','trade_license','TL-A-100'),
 ('41000000-0000-0000-0000-000000000002','31000000-0000-0000-0000-000000000002',
  'Seller B Legal','Seller B Shop','A valid business description for seller B.','01700000002','pending','trade_license','TL-B-200');

-- Supabase Storage grants these operations to authenticated; reproduce that
-- platform grant in this disposable schema so RLS predicates are exercised.
grant select,insert,delete on storage.objects to authenticated;

insert into storage.objects(id,bucket_id,name) values
 ('51000000-0000-0000-0000-000000000001','seller-application-documents',
  '31000000-0000-0000-0000-000000000001/41000000-0000-0000-0000-000000000001/trade-license.pdf'),
 ('51000000-0000-0000-0000-000000000002','seller-application-documents',
  '31000000-0000-0000-0000-000000000002/41000000-0000-0000-0000-000000000002/trade-license.pdf');

insert into public.seller_application_documents(
  id,application_id,user_id,document_type,object_path,original_name,mime_type,byte_size
) values
 ('61000000-0000-0000-0000-000000000001',
  '41000000-0000-0000-0000-000000000001','31000000-0000-0000-0000-000000000001',
  'trade_license',
  '31000000-0000-0000-0000-000000000001/41000000-0000-0000-0000-000000000001/trade-license.pdf',
  'trade-license.pdf','application/pdf',1024),
 ('61000000-0000-0000-0000-000000000002',
  '41000000-0000-0000-0000-000000000002','31000000-0000-0000-0000-000000000002',
  'trade_license',
  '31000000-0000-0000-0000-000000000002/41000000-0000-0000-0000-000000000002/trade-license.pdf',
  'trade-license.pdf','application/pdf',2048);

-- Seller A sees only their own evidence and Storage object.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','31000000-0000-0000-0000-000000000001',false);
do $$
begin
  if (select count(*) from public.seller_application_documents) <> 1 then
    raise exception 'Seller A can see another seller application document';
  end if;
  if (select count(*) from storage.objects where bucket_id='seller-application-documents') <> 1 then
    raise exception 'Seller A can see another seller private evidence object';
  end if;
  begin
    insert into public.seller_application_documents(
      application_id,user_id,document_type,object_path,original_name,mime_type,byte_size
    ) values (
      '41000000-0000-0000-0000-000000000002',
      '31000000-0000-0000-0000-000000000002',
      'trade_license',
      '31000000-0000-0000-0000-000000000002/41000000-0000-0000-0000-000000000002/forged.pdf',
      'forged.pdf','application/pdf',1024
    );
    raise exception 'Seller A inserted a document for Seller B';
  exception when insufficient_privilege then
    null;
  end;
end $$;
reset role;

-- Seller B also sees only their own evidence.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','31000000-0000-0000-0000-000000000002',false);
do $$
begin
  if (select count(*) from public.seller_application_documents) <> 1 then
    raise exception 'Seller B can see another seller application document';
  end if;
  if (select count(*) from storage.objects where bucket_id='seller-application-documents') <> 1 then
    raise exception 'Seller B can see another seller private evidence object';
  end if;
end $$;
reset role;

-- Admin can inspect both applications and both private evidence objects.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','32000000-0000-0000-0000-000000000001',false);
do $test$
begin
  if (select count(*) from public.seller_application_documents) <> 2 then
    raise exception 'Admin cannot see the full seller evidence review queue';
  end if;
  if (select count(*) from storage.objects where bucket_id='seller-application-documents') <> 2 then
    raise exception 'Admin cannot inspect all private seller evidence objects';
  end if;
end $test$;
reset role;

-- Seller A deletes the uploaded object while the application is still pending.
-- The metadata row intentionally remains; approval must fail closed.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','31000000-0000-0000-0000-000000000001',false);
delete from storage.objects
 where bucket_id='seller-application-documents'
   and name='31000000-0000-0000-0000-000000000001/41000000-0000-0000-0000-000000000001/trade-license.pdf';
reset role;

-- Admin cannot approve Seller A with a stale metadata row and missing object.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','32000000-0000-0000-0000-000000000001',false);
do $test$
declare v_blocked boolean := false;
begin
  begin
    perform public.review_seller_application(
      '41000000-0000-0000-0000-000000000001',true,'Evidence reviewed'
    );
  exception when others then
    if sqlerrm <> 'Required business credential file is missing from private Storage' then
      raise;
    end if;
    v_blocked := true;
  end;
  if not v_blocked then
    raise exception 'Admin approved seller application after its Storage object was deleted';
  end if;
  if (select status from public.seller_applications
       where id='41000000-0000-0000-0000-000000000001') <> 'pending' then
    raise exception 'Seller A application changed despite missing credential object';
  end if;

  -- Seller B still has the exact object, so the valid approval path remains usable.
  perform public.review_seller_application(
    '41000000-0000-0000-0000-000000000002',true,'Evidence verified'
  );
  if (select role from public.profiles
       where id='31000000-0000-0000-0000-000000000002') <> 'seller' then
    raise exception 'Valid seller application was not promoted';
  end if;
end $test$;
reset role;

\echo 'Seller evidence owner/admin RLS and live-object approval guard tests passed.'
