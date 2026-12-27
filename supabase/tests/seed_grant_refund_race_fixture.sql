\set ON_ERROR_STOP on
-- Disposable PostgreSQL only; seeds two independent digital purchases for
-- deterministic two-session grant/refund lock interleavings.
insert into auth.users(id,raw_user_meta_data)
values ('21000000-0000-0000-0000-000000000098','{"display_name":"Grant Refund Race Customer"}')
on conflict(id) do nothing;
insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values (
 '72000000-0000-0000-0000-000000000098',
 '11000000-0000-0000-0000-000000000001',
 'Grant refund race fixture','grant-refund-race-fixture',
 'Disposable concurrency fixture','Disposable concurrency fixture',
 'test',5000,'BDT','digital_file','published'
) on conflict(id) do nothing;
-- record_digital_access_grant requires the product's private-file metadata row.
-- This disposable race test exercises entitlement/refund locking, not Storage bytes.
insert into public.product_files(
 product_id,bucket_id,object_path,original_name,mime_type,byte_size,uploaded_by
) values (
 '72000000-0000-0000-0000-000000000098','takiya-product-files',
 '72000000-0000-0000-0000-000000000098/race-fixture.pdf',
 'race-fixture.pdf','application/pdf',1024,
 '11000000-0000-0000-0000-000000000001'
) on conflict(product_id) do nothing;
create table if not exists public.ci_grant_refund_race_fixture (
 scenario text primary key check(scenario in ('grant_first','refund_first')),
 order_id uuid not null,
 payment_id uuid not null,
 order_item_id uuid not null
);
truncate public.ci_grant_refund_race_fixture;
begin;
-- Keep fixture temp tables owned by the migration/test runner, not by either
-- simulated application role. Grant only the cross-role operations required
-- by this disposable test.
create temporary table race_orders(scenario text primary key,order_id uuid) on commit drop;
create temporary table race_payments(scenario text primary key,payment_id uuid) on commit drop;
grant insert,select on race_orders to authenticated;
grant select on race_orders to service_role;
grant insert,select on race_payments to service_role;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000098',true);
insert into race_orders values
 ('grant_first',public.create_order('[{"product_id":"72000000-0000-0000-0000-000000000098","quantity":1}]'::jsonb)),
 ('refund_first',public.create_order('[{"product_id":"72000000-0000-0000-0000-000000000098","quantity":1}]'::jsonb));
reset role;
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
insert into race_payments
select scenario,public.record_verified_order_payment(
 order_id,'test-provider','CI-GRANT-REFUND-'||upper(scenario),5000,5000,'BDT'
) from race_orders;
reset role;
insert into public.ci_grant_refund_race_fixture(scenario,order_id,payment_id,order_item_id)
select ro.scenario,ro.order_id,rp.payment_id,oi.id
from race_orders ro join race_payments rp using(scenario)
join public.order_items oi on oi.order_id=ro.order_id;
commit;
