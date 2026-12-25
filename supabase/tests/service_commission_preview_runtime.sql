\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99400000-0000-0000-0000-000000000001','{"display_name":"Service Preview Customer"}'),
 ('99400000-0000-0000-0000-000000000002','{"display_name":"Service Preview Seller"}'),
 ('99400000-0000-0000-0000-000000000003','{"display_name":"Service Preview Admin"}'),
 ('99400000-0000-0000-0000-000000000004','{"display_name":"Service Preview Outsider"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='seller',is_active=true where id='99400000-0000-0000-0000-000000000002';
update public.profiles set role='admin',is_active=true where id='99400000-0000-0000-0000-000000000003';
update public.profiles set role='customer',is_active=true where id in ('99400000-0000-0000-0000-000000000001','99400000-0000-0000-0000-000000000004');
alter table public.profiles enable trigger guard_profile_update_takiyahub;

insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
values
 ('99410000-0000-0000-0000-000000000001','99400000-0000-0000-0000-000000000002','Service Preview Item','service-preview-item','A service listing for commission preview tests.','Synthetic service listing.','Services',10000,'BDT','service','published'),
 ('99410000-0000-0000-0000-000000000002','99400000-0000-0000-0000-000000000002','Digital Preview Item','digital-preview-item','A digital listing for service commission exclusion tests.','Synthetic digital listing.','Digital',5000,'BDT','digital_file','published')
on conflict(id) do nothing;

-- Policy is zero and preview is off by default; no commission is collected.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99400000-0000-0000-0000-000000000001',true);
select set_config('test.service_mixed_order_id',
 public.create_order(jsonb_build_array(
  jsonb_build_object('product_id','99410000-0000-0000-0000-000000000001','quantity',1),
  jsonb_build_object('product_id','99410000-0000-0000-0000-000000000002','quantity',1)
 ))::text,true);
select set_config('test.service_digital_order_id',
 public.create_order(jsonb_build_array(
  jsonb_build_object('product_id','99410000-0000-0000-0000-000000000002','quantity',1)
 ))::text,true);
do $block$
declare v_preview jsonb;
begin
 v_preview:=public.get_service_commission_preview(current_setting('test.service_mixed_order_id')::uuid);
 if (v_preview->>'estimated_service_fee_minor')::bigint<>0
    or (v_preview->>'commission_bps')::integer<>0
    or (v_preview->>'preview_enabled')::boolean is distinct from false
    or (v_preview->>'collection_enabled')::boolean is distinct from false then
  raise exception 'Service commission must start at zero, preview-off and collection-off';
 end if;
end $block$;
reset role;

-- Only Admin can configure a preview rate; the rate does not enable collection.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99400000-0000-0000-0000-000000000003',true);
select public.manage_service_commission_policy(500,true);
do $block$
begin
 begin
  perform public.manage_service_commission_policy(5001,true);
  raise exception 'Expected excessive service commission rate to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected excessive service commission rate to be rejected' then raise; end if;
 end;
end $block$;
reset role;

-- Customer preview applies the rate only to service lines in a mixed order.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99400000-0000-0000-0000-000000000001',true);
do $block$
declare v_preview jsonb;
begin
 v_preview:=public.get_service_commission_preview(current_setting('test.service_mixed_order_id')::uuid);
 if (v_preview->>'service_gross_minor')::bigint<>10000
    or (v_preview->>'non_service_gross_minor')::bigint<>5000
    or (v_preview->>'commission_bps')::integer<>500
    or (v_preview->>'estimated_service_fee_minor')::bigint<>500
    or (v_preview->>'estimated_service_provider_net_minor')::bigint<>9500
    or (v_preview->>'estimated_total_seller_net_minor')::bigint<>14500
    or (v_preview->>'collection_enabled')::boolean is distinct from false
    or (v_preview->>'preview_only')::boolean is distinct from true then
  raise exception 'Mixed order service-only commission preview is incorrect';
 end if;
 v_preview:=public.get_service_commission_preview(current_setting('test.service_digital_order_id')::uuid);
 if (v_preview->>'service_gross_minor')::bigint<>0
    or (v_preview->>'estimated_service_fee_minor')::bigint<>0 then
  raise exception 'Digital-only order must not receive service commission';
 end if;
end $block$;
reset role;

-- Seller on the order may view the preview; an unrelated account may not.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99400000-0000-0000-0000-000000000002',true);
do $block$
declare v_preview jsonb;
begin
 v_preview:=public.get_service_commission_preview(current_setting('test.service_mixed_order_id')::uuid);
 if (v_preview->>'estimated_service_fee_minor')::bigint<>500 then
  raise exception 'Service seller cannot read its own order preview';
 end if;
end $block$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99400000-0000-0000-0000-000000000004',true);
do $block$
begin
 begin
  perform public.get_service_commission_preview(current_setting('test.service_mixed_order_id')::uuid);
  raise exception 'Expected unrelated account preview access to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected unrelated account preview access to be rejected' then raise; end if;
 end;
end $block$;
reset role;

-- Clients cannot write policy/collection state, and previews never create payment or ledger records.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99400000-0000-0000-0000-000000000002',true);
reset role;
do $block$
declare v_order uuid:=current_setting('test.service_mixed_order_id')::uuid;
begin
 if has_table_privilege('authenticated','public.service_commission_policy','UPDATE')
    or has_table_privilege('authenticated','public.service_commission_policy','INSERT') then
  raise exception 'Clients must not write service commission policy directly';
 end if;
 if has_function_privilege('anon','public.get_service_commission_preview(uuid)','EXECUTE') then
  raise exception 'Anonymous users must not execute service commission preview';
 end if;
 if (select status from public.orders where id=v_order)<>'pending_payment'
    or (select commission_minor from public.orders where id=v_order)<>0
    or exists(select 1 from public.payment_records where order_id=v_order)
    or exists(select 1 from public.ledger_transactions where reference_type='order_payment' and reference_id=v_order) then
  raise exception 'Commission preview must not change order/payment/ledger state';
 end if;
end $block$;
reset role;

rollback;
