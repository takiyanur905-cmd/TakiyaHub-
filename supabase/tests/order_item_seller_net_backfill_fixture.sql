\set ON_ERROR_STOP on
-- Seed a historically paid order using the pre-snapshot payment function.
-- This file runs only in the disposable full-schema CI database, immediately
-- before migration 018, to exercise the migration's deterministic backfill.

insert into auth.users(id,raw_user_meta_data) values
 ('91000000-0000-0000-0000-000000000001','{"display_name":"Snapshot Backfill Seller"}'),
 ('92000000-0000-0000-0000-000000000001','{"display_name":"Snapshot Backfill Customer"}');

update public.profiles
   set role='seller'::public.account_role
 where id='91000000-0000-0000-0000-000000000001';

insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values (
 '93000000-0000-0000-0000-000000000001',
 '91000000-0000-0000-0000-000000000001',
 'Backfill item','snapshot-backfill-item',
 'Backfill test product summary','Backfill test product description',
 'test',1501,'BDT','service','published'
);

insert into public.orders(
 id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor
) values (
 '94000000-0000-0000-0000-000000000001',
 '92000000-0000-0000-0000-000000000001',
 'pending_payment','BDT',1501,0,1501
);

insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor
) values (
 '94000000-0000-0000-0000-000000000001',
 '93000000-0000-0000-0000-000000000001',
 '91000000-0000-0000-0000-000000000001',
 'Backfill item',1501,1,1501
);

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '94000000-0000-0000-0000-000000000001',
 'snapshot-backfill-test','SNAPSHOT-BACKFILL-REF-001',1501,1501,'BDT'
);
reset role;

do $$
begin
 if (select status from public.orders where id='94000000-0000-0000-0000-000000000001')<>'paid' then
   raise exception 'backfill fixture order did not reach paid state';
 end if;
 -- The migration immediately following this fixture must populate the new snapshot column.
end $$;
