\\set ON_ERROR_STOP on
begin;
insert into auth.users(id,raw_user_meta_data) values
 ('99300000-0000-0000-0000-000000000001','{"display_name":"Affiliate Applicant"}'),
 ('99300000-0000-0000-0000-000000000002','{"display_name":"Affiliate Customer"}'),
 ('99300000-0000-0000-0000-000000000003','{"display_name":"Affiliate Admin"}'),
 ('99300000-0000-0000-0000-000000000004','{"display_name":"Affiliate Seller"}'),
 ('99300000-0000-0000-0000-000000000005','{"display_name":"Affiliate Outsider"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='admin',is_active=true where id='99300000-0000-0000-0000-000000000003';
update public.profiles set role='seller',is_active=true where id='99300000-0000-0000-0000-000000000004';
update public.profiles set role='customer',is_active=true where id in ('99300000-0000-0000-0000-000000000001','99300000-0000-0000-0000-000000000002','99300000-0000-0000-0000-000000000005');
alter table public.profiles enable trigger guard_profile_update_takiyahub;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000001',true);
select set_config('test.affiliate_code',public.apply_for_affiliate(),true);
do $block$
begin
 if (select status from public.affiliate_accounts where user_id=auth.uid())<>'pending' then
   raise exception 'Affiliate application must begin pending';
 end if;
 begin
  perform public.apply_for_affiliate();
  raise exception 'Duplicate affiliate application should fail';
 exception when raise_exception then
  if sqlerrm='Duplicate affiliate application should fail' then raise; end if;
 end;
end $block$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000003',true);
select public.manage_affiliate_account('99300000-0000-0000-0000-000000000001','approved',500);
reset role;

-- Customer attributes exactly one approved referral before ordering.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
select public.attribute_affiliate_referral(current_setting('test.affiliate_code'));
do $block$
begin
 begin
  perform public.attribute_affiliate_referral(current_setting('test.affiliate_code'));
  raise exception 'Duplicate referral attribution should fail';
 exception when raise_exception then
  if sqlerrm='Duplicate referral attribution should fail' then raise; end if;
 end;
end $block$;
reset role;

insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
values('99310000-0000-0000-0000-000000000001','99300000-0000-0000-0000-000000000004',
 'Affiliate test product','affiliate-test-product','Affiliate runtime test product description.',
 'Synthetic product for affiliate preview testing.','Test',10000,'BDT','service','published')
on conflict(id) do nothing;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
select set_config('test.affiliate_order_id',public.create_order(jsonb_build_array(
 jsonb_build_object('product_id','99310000-0000-0000-0000-000000000001','quantity',1)
))::text,true);
do $block$
declare v_preview jsonb;
begin
 v_preview:=public.get_affiliate_commission_preview(current_setting('test.affiliate_order_id')::uuid);
 if (v_preview->>'attributed')::boolean is distinct from true
    or (v_preview->>'commission_bps')::integer<>500
    or (v_preview->>'estimated_commission_minor')::bigint<>500
    or (v_preview->>'collection_enabled')::boolean is distinct from false
    or (v_preview->>'payout_enabled')::boolean is distinct from false then
   raise exception 'Affiliate commission preview calculation or disabled collection is incorrect';
 end if;
end $block$;
reset role;

-- An unrelated user cannot inspect another customer's order estimate.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000005',true);
do $block$
begin
 begin
  perform public.get_affiliate_commission_preview(current_setting('test.affiliate_order_id')::uuid);
  raise exception 'Unrelated order preview should fail';
 exception when raise_exception then
  if sqlerrm='Unrelated order preview should fail' then raise; end if;
 end;
end $block$;
reset role;

-- Non-admins cannot configure commission rates or write attribution rows.
do $block$
begin
 if has_table_privilege('authenticated','public.affiliate_accounts','UPDATE')
    or has_table_privilege('authenticated','public.affiliate_attributions','INSERT') then
   raise exception 'Direct affiliate table mutation must be denied';
 end if;
 if has_function_privilege('anon','public.manage_affiliate_account(uuid,text,integer)','EXECUTE') then
   raise exception 'Anonymous affiliate administration must be denied';
 end if;
 if exists(select 1 from public.ledger_transactions where reference_type='affiliate_commission')
    or exists(select 1 from public.payment_records where order_id=current_setting('test.affiliate_order_id')::uuid) then
   raise exception 'Affiliate preview must not create payment or ledger records';
 end if;
end $block$;
rollback;
