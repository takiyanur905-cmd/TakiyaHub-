\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99300000-0000-0000-0000-000000000001','{"display_name":"Promotion Buyer"}'),
 ('99300000-0000-0000-0000-000000000002','{"display_name":"Promotion Seller"}'),
 ('99300000-0000-0000-0000-000000000003','{"display_name":"Promotion Admin"}'),
 ('99300000-0000-0000-0000-000000000004','{"display_name":"Other Buyer"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='seller',is_active=true where id='99300000-0000-0000-0000-000000000002';
update public.profiles set role='admin',is_active=true where id='99300000-0000-0000-0000-000000000003';
update public.profiles set role='customer',is_active=true where id in ('99300000-0000-0000-0000-000000000001','99300000-0000-0000-0000-000000000004');
alter table public.profiles enable trigger guard_profile_update_takiyahub;

-- No plan is priced or available by default; a configured active plan requires an explicit positive BDT amount.
set local role anon;
do $block$
begin
 if (select count(*) from public.classified_promotion_plans where is_active=true)<>0 then
   raise exception 'Classified promotion plans must start inactive and unpriced';
 end if;
 if has_column_privilege('anon','public.classified_promotion_orders','provider_reference','SELECT')
    or has_column_privilege('anon','public.classified_promotion_orders','purchaser_id','SELECT') then
   raise exception 'Anonymous users must not read promotion payment references or purchaser identifiers';
 end if;
end $block$;
reset role;

-- Seller creates a classified listing for moderation.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
insert into public.classified_listings(id,owner_id,title,description,category,district,price_minor,status)
values('99310000-0000-0000-0000-000000000001','99300000-0000-0000-0000-000000000002',
 'Demo classified promotion listing','A test classified listing used only for the promotion monetization Release Gate.','goods','Cumilla',250000,'pending_review');
reset role;

-- Only Admin can configure prices; zero-priced active plans are rejected.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000003',true);
select public.manage_classified_promotion_plan('featured_7d','Featured listing · 7 days',7,5000,true);
do $block$
begin
 begin
  perform public.manage_classified_promotion_plan('urgent_7d','Urgent badge · 7 days',7,0,true);
  raise exception 'Expected zero-priced active plan to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected zero-priced active plan to be rejected' then raise; end if;
 end;
end $block$;
select public.review_phase3_listing('classified','99310000-0000-0000-0000-000000000001',true,null);
reset role;

-- Non-admin users cannot change plan prices, even though the RPC is authenticated-callable.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
do $block$
begin
 begin
  perform public.manage_classified_promotion_plan('featured_7d','Attacker price',7,1,true);
  raise exception 'Expected non-admin plan update to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected non-admin plan update to be rejected' then raise; end if;
 end;
end $block$;
-- A non-owner cannot create a promotion order for another user's listing.
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000004',true);
do $block$
begin
 begin
  perform public.create_classified_promotion_order('99310000-0000-0000-0000-000000000001','featured_7d','99320000-0000-0000-0000-000000000099');
  raise exception 'Expected non-owner promotion purchase to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected non-owner promotion purchase to be rejected' then raise; end if;
 end;
end $block$;
reset role;

-- Listing owner creates one pending order; retries are idempotent and do not duplicate pending orders.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
select set_config('test.classified_promotion_order_id',
 public.create_classified_promotion_order('99310000-0000-0000-0000-000000000001','featured_7d','99320000-0000-0000-0000-000000000001')::text,true);
do $block$
declare v_first uuid; v_retry uuid; v_count integer;
begin
 v_first:=current_setting('test.classified_promotion_order_id')::uuid;
 v_retry:=public.create_classified_promotion_order('99310000-0000-0000-0000-000000000001','featured_7d','99320000-0000-0000-0000-000000000001');
 if v_first<>v_retry then raise exception 'Idempotent retry created a different promotion order'; end if;
 v_retry:=public.create_classified_promotion_order('99310000-0000-0000-0000-000000000001','featured_7d','99320000-0000-0000-0000-000000000002');
 if v_first<>v_retry then raise exception 'Duplicate pending promotion order was not reused'; end if;
 select count(*) into v_count from public.classified_promotion_orders
  where listing_id='99310000-0000-0000-0000-000000000001' and status='pending_payment';
 if v_count<>1 then raise exception 'More than one pending promotion order exists for one listing/plan'; end if;
 if (select amount_minor from public.classified_promotion_orders where id=v_first)<>5000 then
  raise exception 'Promotion order did not snapshot the configured price';
 end if;
 if has_table_privilege('authenticated','public.classified_promotion_orders','INSERT')
    or has_table_privilege('authenticated','public.classified_promotion_orders','UPDATE')
    or has_table_privilege('authenticated','public.classified_promotion_plans','UPDATE') then
  raise exception 'Clients must not write promotion orders or plans directly';
 end if;
 if has_function_privilege('authenticated','public.record_classified_promotion_payment(uuid,text,text,bigint,text)','EXECUTE') then
  raise exception 'Authenticated users must not execute the payment confirmation RPC';
 end if;
end $block$;
reset role;

-- A changed plan price cannot rewrite the amount already quoted in a pending order.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000003',true);
select public.manage_classified_promotion_plan('featured_7d','Featured listing · 7 days',7,7000,true);
reset role;

-- Service-role payment recording requires exact amount/currency, is idempotent, and activates only after confirmation.
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
select public.record_classified_promotion_payment(
 current_setting('test.classified_promotion_order_id')::uuid,
 'gateway-fixture','classified-promo-reference-001',5000,'BDT'
);
select public.record_classified_promotion_payment(
 current_setting('test.classified_promotion_order_id')::uuid,
 'gateway-fixture','classified-promo-reference-001',5000,'BDT'
);
reset role;
do $block$
declare v_status text; v_expiry timestamptz; v_amount bigint;
begin
 select status,expires_at,amount_minor into v_status,v_expiry,v_amount
  from public.classified_promotion_orders
  where id=current_setting('test.classified_promotion_order_id')::uuid;
 if v_status<>'active' or v_expiry<=now() or v_amount<>5000 then
  raise exception 'Verified payment did not activate the exact price-snapshot promotion';
 end if;
end $block$;
reset role;

-- A second pending order cannot be activated with a mismatched amount or currency.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
select set_config('test.classified_promotion_order_2',
 public.create_classified_promotion_order('99310000-0000-0000-0000-000000000001','featured_7d','99320000-0000-0000-0000-000000000003')::text,true);
reset role;
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
do $block$
begin
 begin
  perform public.record_classified_promotion_payment(
   current_setting('test.classified_promotion_order_2')::uuid,
   'gateway-fixture','classified-promo-reference-002',6999,'BDT'
  );
  raise exception 'Expected mismatched payment amount to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected mismatched payment amount to be rejected' then raise; end if;
 end;
end $block$;
do $block$
begin
 begin
  perform public.record_classified_promotion_payment(
   current_setting('test.classified_promotion_order_2')::uuid,
   'gateway-fixture','classified-promo-reference-002',7000,'USD'
  );
  raise exception 'Expected mismatched payment currency to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected mismatched payment currency to be rejected' then raise; end if;
 end;
end $block$;
reset role;

-- Public catalog sees only active promotion metadata; private payment and purchaser columns remain inaccessible.
set local role anon;
do $block$
declare v_count integer;
begin
 select count(*) into v_count from public.classified_active_promotions
  where listing_id='99310000-0000-0000-0000-000000000001' and plan_code='featured_7d';
 if v_count<>1 then raise exception 'Public catalog cannot see a paid active classified promotion'; end if;
 if (select count(*) from public.classified_promotion_plans where code='urgent_7d')<>0 then
  raise exception 'Anonymous users can see inactive promotion plans';
 end if;
 if has_column_privilege('anon','public.classified_promotion_orders','provider_reference','SELECT')
    or has_column_privilege('anon','public.classified_promotion_orders','purchaser_id','SELECT') then
  raise exception 'Anonymous users can read private payment metadata';
 end if;
end $block$;
reset role;

rollback;
