\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99600000-0000-0000-0000-000000000001','{"display_name":"Affiliate Registry Admin"}'),
 ('99600000-0000-0000-0000-000000000002','{"display_name":"Affiliate Registry User"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='admin',is_active=true where id='99600000-0000-0000-0000-000000000001';
update public.profiles set role='customer',is_active=true where id='99600000-0000-0000-0000-000000000002';
alter table public.profiles enable trigger guard_profile_update_takiyahub;

-- Admin can record program application status without publishing a link.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000001',true);
select public.manage_affiliate_partner(
 'sample-partner','Sample Partner','pending','shop.example',
 null,'Some purchases through our links may earn TakiyaHub a commission.'
);
do $block$
declare v_status text; v_enabled boolean;
begin
 select program_status,is_enabled into v_status,v_enabled
 from public.affiliate_partner_registry where partner_code='sample-partner';
 if v_status<>'pending' or v_enabled then
  raise exception 'Pending affiliate partner must remain unpublished';
 end if;
end $block$;

-- Only approved HTTPS links matching the exact partner host can be recorded.
select public.manage_affiliate_partner(
 'sample-partner','Sample Partner','approved','shop.example',
 'https://shop.example/track?ref=takiyahub',
 'Some purchases through our links may earn TakiyaHub a commission.'
);
do $block$
declare v_status text; v_enabled boolean; v_count integer;
begin
 select program_status,is_enabled into v_status,v_enabled
 from public.affiliate_partner_registry where partner_code='sample-partner';
 if v_status<>'approved' or v_enabled then
  raise exception 'Approved partner must remain disabled until a separate release';
 end if;
 select count(*) into v_count from public.active_affiliate_partners;
 if v_count<>0 then raise exception 'No affiliate link may be publicly active in this draft'; end if;
end $block$;

do $block$
begin
 begin
  perform public.manage_affiliate_partner('Bad Code','Sample Partner','pending','shop.example',null,'Some purchases through our links may earn TakiyaHub a commission.');
  raise exception 'Expected invalid partner code to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected invalid partner code to be rejected' then raise; end if;
 end;
 begin
  perform public.manage_affiliate_partner('http-partner','Sample Partner','approved','shop.example','http://shop.example/track','Some purchases through our links may earn TakiyaHub a commission.');
  raise exception 'Expected HTTP affiliate URL to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected HTTP affiliate URL to be rejected' then raise; end if;
 end;
 begin
  perform public.manage_affiliate_partner('host-mismatch','Sample Partner','approved','shop.example','https://other.example/track','Some purchases through our links may earn TakiyaHub a commission.');
  raise exception 'Expected mismatched affiliate host to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected mismatched affiliate host to be rejected' then raise; end if;
 end;
 begin
  perform public.manage_affiliate_partner('pending-url','Sample Partner','pending','shop.example','https://shop.example/track','Some purchases through our links may earn TakiyaHub a commission.');
  raise exception 'Expected URL before partner approval to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected URL before partner approval to be rejected' then raise; end if;
 end;
end $block$;
reset role;

-- Unrelated users cannot inspect the registry or manage partners; public view stays empty.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99600000-0000-0000-0000-000000000002',true);
do $block$
declare v_count integer;
begin
 select count(*) into v_count from public.affiliate_partner_registry;
 if v_count<>0 then raise exception 'Non-admin can read private affiliate partner registry'; end if;
 if has_table_privilege('authenticated','public.affiliate_partner_registry','UPDATE')
    or has_table_privilege('authenticated','public.affiliate_partner_registry','INSERT') then
  raise exception 'Clients must not write affiliate partner registry directly';
 end if;
 if has_function_privilege('anon','public.manage_affiliate_partner(text,text,text,text,text,text)','EXECUTE') then
  raise exception 'Anonymous users must not manage affiliate partners';
 end if;
 begin
  perform public.manage_affiliate_partner('user-partner','User Partner','pending','shop.example',null,'Some purchases through our links may earn TakiyaHub a commission.');
  raise exception 'Expected non-admin affiliate partner update to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected non-admin affiliate partner update to be rejected' then raise; end if;
 end;
end $block$;
reset role;

set local role anon;
do $block$
declare v_count integer;
begin
 select count(*) into v_count from public.active_affiliate_partners;
 if v_count<>0 then raise exception 'Anonymous visitors can see an unpublished affiliate link'; end if;
end $block$;
reset role;

do $block$
begin
 if to_regclass('public.affiliate_click_events') is not null then
  raise exception 'Affiliate click tracking must not be created in this readiness batch';
 end if;
end $block$;

rollback;
