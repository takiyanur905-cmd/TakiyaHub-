\set ON_ERROR_STOP on
begin;
insert into auth.users(id,raw_user_meta_data) values
 ('99700000-0000-0000-0000-000000000001','{"display_name":"Classified Admin"}'),
 ('99700000-0000-0000-0000-000000000002','{"display_name":"Classified Seller"}'),
 ('99700000-0000-0000-0000-000000000003','{"display_name":"Classified Customer"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='admin',is_active=true where id='99700000-0000-0000-0000-000000000001';
update public.profiles set role='seller',is_active=true where id='99700000-0000-0000-0000-000000000002';
update public.profiles set role='customer',is_active=true where id='99700000-0000-0000-0000-000000000003';
alter table public.profiles enable trigger guard_profile_update_takiyahub;

do $$
begin
 if has_table_privilege('anon','public.classified_ads','SELECT')
    or has_table_privilege('authenticated','public.classified_ads','SELECT') then
  raise exception 'Base classified table must not be directly readable by clients';
 end if;
 if not has_table_privilege('anon','public.classified_ads_public','SELECT') then
  raise exception 'Public safe classified view must be readable';
 end if;
 if has_function_privilege('anon','public.create_classified_ad(text,text,text,bigint,text,text,text)','EXECUTE')
    or has_function_privilege('anon','public.review_classified_ad(uuid,boolean,text)','EXECUTE') then
  raise exception 'Anonymous callers must not execute classified write RPCs';
 end if;
 if position('contact_value' in pg_get_viewdef('public.classified_ads_public'::regclass))>0
    or position('contact_method' in pg_get_viewdef('public.classified_ads_public'::regclass))>0 then
  raise exception 'Public classified view must not expose seller contact details';
 end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000002',true);
select public.create_classified_ad(
 'Used study desk for sale','Furniture',
 'Solid wooden study desk in good condition with minor surface wear.',
 450000,'Dhaka','phone','01700000000');
select set_config('test.classified_ad_id',id::text,true)
from public.classified_ads where seller_id=auth.uid();
do $$
begin
 if (select count(*) from public.get_my_classified_ads())<>1 then
  raise exception 'Seller must see their own classified ad';
 end if;
 begin
  perform public.review_classified_ad(current_setting('test.classified_ad_id')::uuid,true,null);
  raise exception 'Seller must not review classified ads';
 exception when raise_exception then
  if sqlerrm='Seller must not review classified ads' then raise; end if;
 end;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000003',true);
do $$
begin
 begin
  perform public.create_classified_ad('Customer ad','Other',
   'A customer must not be able to create classified marketplace listings.',
   100,'Dhaka','email','customer@example.test');
  raise exception 'Customer must not create classified ads';
 exception when raise_exception then
  if sqlerrm='Customer must not create classified ads' then raise; end if;
 end;
 if (select count(*) from public.classified_ads_public)<>0 then
  raise exception 'Pending ad must not be publicly visible';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000001',true);
select public.admin_list_classified_ads();
select public.review_classified_ad(current_setting('test.classified_ad_id')::uuid,true,null);
reset role;

set local role anon;
select set_config('request.jwt.claim.role','anon',true);
do $$
begin
 if (select count(*) from public.classified_ads_public)<>1 then
  raise exception 'Admin-approved ad should appear in public catalogue';
 end if;
 if exists(select 1 from public.classified_ads_public where id=current_setting('test.classified_ad_id')::uuid) is not true then
  raise exception 'Approved ad missing from public view';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000002',true);
select public.update_classified_ad(
 current_setting('test.classified_ad_id')::uuid,'Updated study desk for sale','Furniture',
 'Updated description: solid wooden desk, clean and ready for pickup.',
 430000,'Dhaka','phone','01700000000');
do $$
begin
 if exists(select 1 from public.classified_ads_public where id=current_setting('test.classified_ad_id')::uuid) then
  raise exception 'Edited ad must return to pending review and disappear from public catalogue';
 end if;
 if (select status from public.classified_ads where id=current_setting('test.classified_ad_id')::uuid)<>'pending_review' then
  raise exception 'Edited listing must require re-review';
 end if;
end $$;
reset role;
rollback;
