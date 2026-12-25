\set ON_ERROR_STOP on
begin;
insert into auth.users(id,raw_user_meta_data)
values
 ('99600000-0000-0000-0000-000000000001','{"display_name":"Sponsored Admin"}'),
 ('99600000-0000-0000-0000-000000000002','{"display_name":"Sponsored Seller"}'),
 ('99600000-0000-0000-0000-000000000003','{"display_name":"Sponsored Customer"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='admin',is_active=true where id='99600000-0000-0000-0000-000000000001';
update public.profiles set role='seller',is_active=true where id='99600000-0000-0000-0000-000000000002';
update public.profiles set role='customer',is_active=true where id='99600000-0000-0000-0000-000000000003';
alter table public.profiles enable trigger guard_profile_update_takiyahub;

insert into public.products(seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status,published_at)
values('99600000-0000-0000-0000-000000000002','Sponsored Test Product','sponsored-test-product','A test product summary','A longer test product description for sponsored campaign coverage.','Digital',10000,'BDT','service','published',now())
on conflict(slug) do nothing;

-- The two plans are seeded disabled and have no usable price.
do $$
begin
 if exists(select 1 from public.sponsored_ad_plans where is_active or amount_minor<>0) then
  raise exception 'Sponsored plans must start inactive and unpriced';
 end if;
 if has_table_privilege('authenticated','public.sponsored_ad_campaigns','INSERT')
    or has_table_privilege('authenticated','public.sponsored_ad_campaigns','UPDATE')
    or has_table_privilege('authenticated','public.sponsored_ad_plans','UPDATE') then
  raise exception 'Clients must not write sponsored campaign or plan tables directly';
 end if;
 if has_function_privilege('authenticated','public.record_sponsored_ad_payment(uuid,text,text,bigint)','EXECUTE') then
  raise exception 'Client must not execute verified-payment RPC';
 end if;
end $$;

-- Admin explicitly prices and enables the plan; this does not enable payment collection.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000001',true);
do $$
begin
 begin
  perform public.manage_sponsored_ad_plan('home_banner_7d','Wrong placement','catalog_featured',7,2500,true);
  raise exception 'Expected sponsored plan placement mismatch to fail';
 exception when raise_exception then
  if sqlerrm='Expected sponsored plan placement mismatch to fail' then raise; end if;
 end;
 begin
  perform public.manage_sponsored_ad_plan('catalog_featured_7d','Wrong duration','catalog_featured',14,2500,true);
  raise exception 'Expected sponsored plan duration mismatch to fail';
 exception when raise_exception then
  if sqlerrm='Expected sponsored plan duration mismatch to fail' then raise; end if;
 end;
end $$;
select public.manage_sponsored_ad_plan('catalog_featured_7d','Featured catalogue · 7 days','catalog_featured',7,2500,true);
reset role;

-- Seller creates an idempotent pending campaign for their own published product.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000002',true);
select public.request_sponsored_ad_campaign(
 (select id from public.products where slug='sponsored-test-product'),
 'catalog_featured_7d','Sponsored product headline','A clear sponsored campaign description.',
 '99600000-0000-0000-0000-000000000101'
);
do $$
declare v_first uuid; v_second uuid;
begin
 select id into v_first from public.sponsored_ad_campaigns where advertiser_id=auth.uid();
 v_second:=public.request_sponsored_ad_campaign(
  (select id from public.products where slug='sponsored-test-product'),
  'catalog_featured_7d','Sponsored product headline','A clear sponsored campaign description.',
  '99600000-0000-0000-0000-000000000101');
 if v_first is distinct from v_second then raise exception 'Idempotent retry created another campaign'; end if;
 begin
  perform public.request_sponsored_ad_campaign(
   (select id from public.products where slug='sponsored-test-product'),
   'catalog_featured_7d','Different headline','A different sponsored campaign description.',
   '99600000-0000-0000-0000-000000000101');
  raise exception 'Expected changed payload with reused idempotency key to fail';
 exception when raise_exception then
  if sqlerrm='Expected changed payload with reused idempotency key to fail' then raise; end if;
 end;
end $$;
select set_config('test.sponsored_campaign_id',id::text,true) from public.sponsored_ad_campaigns where advertiser_id='99600000-0000-0000-0000-000000000002';
reset role;

-- A different customer cannot sponsor the seller's product.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000003',true);
do $$
begin
 begin
  perform public.request_sponsored_ad_campaign(
   (select id from public.products where slug='sponsored-test-product'),
   'catalog_featured_7d','Not owner campaign','A customer cannot sponsor another seller product.',
   '99600000-0000-0000-0000-000000000102');
  raise exception 'Expected non-seller request to fail';
 exception when raise_exception then
  if sqlerrm='Expected non-seller request to fail' then raise; end if;
 end;
end $$;
reset role;

-- Admin approves creative; it remains invisible until verified payment.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000001',true);
select public.review_sponsored_ad_campaign(
 current_setting('test.sponsored_campaign_id')::uuid,
 true,null);
reset role;

-- A second pending campaign must not accept payment before Admin approval.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000002',true);
select public.request_sponsored_ad_campaign(
 (select id from public.products where slug='sponsored-test-product'),
 'catalog_featured_7d','Pending sponsored headline','This pending campaign is not yet approved.',
 '99600000-0000-0000-0000-000000000103'
);
select set_config('test.sponsored_pending_campaign_id',id::text,true)
from public.sponsored_ad_campaigns where idempotency_key='99600000-0000-0000-0000-000000000103';
reset role;

-- Payment callback is service-role-only, amount-bound and idempotent.
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
do $$
begin
 begin
  perform public.record_sponsored_ad_payment(
   current_setting('test.sponsored_pending_campaign_id')::uuid,
   'test_gateway','pending-campaign-payment-001',2500);
  raise exception 'Expected unapproved campaign payment to fail';
 exception when raise_exception then
  if sqlerrm='Expected unapproved campaign payment to fail' then raise; end if;
 end;
end $$;
select public.record_sponsored_ad_payment(
 current_setting('test.sponsored_campaign_id')::uuid,
 'test_gateway','sponsored-payment-reference-001',2500);
select public.record_sponsored_ad_payment(
 current_setting('test.sponsored_campaign_id')::uuid,
 'test_gateway','sponsored-payment-reference-001',2500);
do $$
begin
 begin
  perform public.record_sponsored_ad_payment(
   current_setting('test.sponsored_campaign_id')::uuid,
   'test_gateway','sponsored-payment-reference-001',2400);
  raise exception 'Expected mismatched payment amount to fail';
 exception when raise_exception then
  if sqlerrm='Expected mismatched payment amount to fail' then raise; end if;
 end;
end $$;
reset role;

-- Only the approved + paid + currently published product enters public inventory.
set local role anon;
select set_config('request.jwt.claim.role','anon',true);
do $$
declare v_count integer;
begin
 select count(*) into v_count from public.sponsored_ad_inventory;
 if v_count<>1 then raise exception 'Approved paid sponsored campaign missing from public inventory'; end if;
end $$;
reset role;

-- No ad impression/click or ledger/payment rows are fabricated by campaign creation.
do $$
begin
 if (select count(*) from public.ledger_transactions where reference_type='sponsored_ad')<>0 then
  raise exception 'Sponsored campaign draft must not create ledger entries';
 end if;
end $$;
rollback;
