\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99500000-0000-0000-0000-000000000001','{"display_name":"Ads Readiness Admin"}'),
 ('99500000-0000-0000-0000-000000000002','{"display_name":"Ads Readiness Customer"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='admin',is_active=true where id='99500000-0000-0000-0000-000000000001';
update public.profiles set role='customer',is_active=true where id='99500000-0000-0000-0000-000000000002';
alter table public.profiles enable trigger guard_profile_update_takiyahub;

-- Default publisher state and all ad slots are disabled.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99500000-0000-0000-0000-000000000001',true);
do $block$
declare v_publisher record; v_slots integer;
begin
 select publisher_id,site_review_status,consent_status,ads_enabled into v_publisher from public.ad_publisher_readiness where singleton=true;
 if v_publisher.publisher_id is not null or v_publisher.site_review_status<>'not_submitted'
    or v_publisher.consent_status<>'not_configured' or v_publisher.ads_enabled then
  raise exception 'AdSense publisher must start unconfigured and disabled';
 end if;
 select count(*) into v_slots from public.ad_placements where is_enabled=false;
 if v_slots<>4 then raise exception 'All four reserved ad placements must start disabled'; end if;
 if has_table_privilege('authenticated','public.ad_publisher_readiness','UPDATE')
    or has_table_privilege('authenticated','public.ad_placements','UPDATE') then
  raise exception 'Clients must not update AdSense readiness or placements directly';
 end if;
end $block$;
reset role;

-- Admin may record real publisher and review/CMP readiness, but cannot enable ad serving.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99500000-0000-0000-0000-000000000001',true);
select public.manage_adsense_readiness('pub-1234567890123456','under_review','not_configured');
do $block$
declare v_ads boolean; v_status text;
begin
 select ads_enabled,site_review_status into v_ads,v_status from public.ad_publisher_readiness where singleton=true;
 if v_ads or v_status<>'under_review' then raise exception 'Review state must not enable ads'; end if;
end $block$;
do $block$
begin
 begin
  perform public.manage_adsense_readiness('pub-invalid','under_review','not_configured');
  raise exception 'Expected malformed publisher ID to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected malformed publisher ID to be rejected' then raise; end if;
 end;
end $block$;
do $block$
begin
 begin
  perform public.manage_adsense_readiness(null,'approved','not_configured');
  raise exception 'Expected approved site without publisher ID to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected approved site without publisher ID to be rejected' then raise; end if;
 end;
end $block$;
select public.manage_adsense_readiness('pub-1234567890123456','approved','certified_cmp_ready');
do $block$
declare v_ads boolean; v_consent text;
begin
 select ads_enabled,consent_status into v_ads,v_consent from public.ad_publisher_readiness where singleton=true;
 if v_ads or v_consent<>'certified_cmp_ready' then
  raise exception 'External approval/CMP readiness must still leave ad serving disabled';
 end if;
end $block$;
reset role;

-- Even the database owner cannot turn ads or placements on under this draft schema.
do $block$
begin
 begin
  update public.ad_publisher_readiness set ads_enabled=true where singleton=true;
  raise exception 'Expected ads_enabled structural check to reject activation';
 exception when check_violation then null;
 end;
 begin
  update public.ad_placements set is_enabled=true where placement_code='home_top';
  raise exception 'Expected ad placement structural check to reject activation';
 exception when check_violation then null;
 end;
end $block$;

-- Non-admins cannot inspect publisher readiness or configure it.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99500000-0000-0000-0000-000000000002',true);
do $block$
declare v_count integer;
begin
 select count(*) into v_count from public.ad_publisher_readiness;
 if v_count<>0 then raise exception 'Non-admin can read publisher readiness'; end if;
 begin
  perform public.manage_adsense_readiness('pub-1234567890123456','approved','certified_cmp_ready');
  raise exception 'Expected non-admin readiness update to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected non-admin readiness update to be rejected' then raise; end if;
 end;
end $block$;
reset role;

rollback;
