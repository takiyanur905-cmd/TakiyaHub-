\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99700000-0000-0000-0000-000000000001','{"display_name":"Sponsored Campaign Owner"}'),
 ('99700000-0000-0000-0000-000000000002','{"display_name":"Sponsored Campaign Admin"}'),
 ('99700000-0000-0000-0000-000000000003','{"display_name":"Sponsored Campaign Outsider"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='customer',is_active=true where id in ('99700000-0000-0000-0000-000000000001','99700000-0000-0000-0000-000000000003');
update public.profiles set role='admin',is_active=true where id='99700000-0000-0000-0000-000000000002';
alter table public.profiles enable trigger guard_profile_update_takiyahub;

-- The request, payment and publication controls are structurally false.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000002',true);
do $block$
declare v_config public.sponsored_campaign_config%rowtype;
begin
 select * into v_config from public.sponsored_campaign_config where singleton=true;
 if v_config.request_enabled or v_config.payment_enabled or v_config.publish_enabled then
  raise exception 'Sponsored campaign request/payment/publication must start disabled';
 end if;
end $block$;
reset role;

-- Even an authenticated owner cannot submit a campaign request while the release flags are false.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000001',true);
do $block$
begin
 begin
  perform public.submit_sponsored_campaign(
   'Example Campaign','home_top','Example headline','An example campaign description for review.',
   'https://example.com/campaign',null,7
  );
  raise exception 'Expected sponsored campaign submission to remain disabled';
 exception when raise_exception then
  if sqlerrm='Expected sponsored campaign submission to remain disabled' then raise; end if;
  if position('disabled pending payment' in sqlerrm)=0 then raise; end if;
 end;
end $block$;
reset role;

-- Create disposable review fixtures as database owner.
insert into public.sponsored_campaign_requests(
 id,owner_id,campaign_name,placement_code,headline,body,destination_url,requested_duration_days,status,is_enabled
) values
 ('99710000-0000-0000-0000-000000000001','99700000-0000-0000-0000-000000000001',
  'Campaign One','home_top','Campaign headline one','A clear description for the first sponsored campaign.',
  'https://example.com/one',7,'pending_review',false),
 ('99710000-0000-0000-0000-000000000002','99700000-0000-0000-0000-000000000001',
  'Campaign Two','market_inline','Campaign headline two','A clear description for the second sponsored campaign.',
  'https://example.com/two',14,'pending_review',false);

-- Admin can quote or reject; neither decision makes a campaign public.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000002',true);
do $block$
declare v_status text; v_amount bigint; v_enabled boolean;
begin
 v_status:=public.review_sponsored_campaign('99710000-0000-0000-0000-000000000001','quote',25000,'7-day draft quote');
 if v_status<>'quoted' then raise exception 'Admin quote did not set quoted state'; end if;
 select status,quoted_amount_minor,is_enabled into v_status,v_amount,v_enabled
 from public.sponsored_campaign_requests where id='99710000-0000-0000-0000-000000000001';
 if v_status<>'quoted' or v_amount<>25000 or v_enabled then
  raise exception 'Quoted campaign must remain unpublished and unpaid';
 end if;
 v_status:=public.review_sponsored_campaign('99710000-0000-0000-0000-000000000002','reject',null,'Creative needs revision');
 if v_status<>'rejected' then raise exception 'Admin rejection did not set rejected state'; end if;
end $block$;
do $block$
begin
 begin
  perform public.review_sponsored_campaign('99710000-0000-0000-0000-000000000001','quote',0,'Invalid quote');
  raise exception 'Expected zero quote to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected zero quote to be rejected' then raise; end if;
 end;
 begin
  perform public.review_sponsored_campaign('99710000-0000-0000-0000-000000000001',null,null,null);
  raise exception 'Expected null decision to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected null decision to be rejected' then raise; end if;
 end;
end $block$;
reset role;

-- Owner can read their own request; unrelated account cannot.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000001',true);
do $block$
declare v_count integer;
begin
 select count(*) into v_count from public.sponsored_campaign_requests where id='99710000-0000-0000-0000-000000000001';
 if v_count<>1 then raise exception 'Campaign owner cannot read own quote'; end if;
end $block$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99700000-0000-0000-0000-000000000003',true);
do $block$
declare v_count integer;
begin
 select count(*) into v_count from public.sponsored_campaign_requests;
 if v_count<>0 then raise exception 'Unrelated user can read sponsored campaign requests'; end if;
 begin
  perform public.review_sponsored_campaign('99710000-0000-0000-0000-000000000001','reject',null,'Not Admin');
  raise exception 'Expected non-admin campaign review to be rejected';
 exception when raise_exception then
  if sqlerrm='Expected non-admin campaign review to be rejected' then raise; end if;
 end;
 if has_table_privilege('authenticated','public.sponsored_campaign_requests','INSERT')
    or has_table_privilege('authenticated','public.sponsored_campaign_requests','UPDATE') then
  raise exception 'Clients must not write sponsored campaign requests directly';
 end if;
end $block$;
reset role;

-- Structural checks prevent enabling publication or request/payment controls.
do $block$
begin
 begin
  update public.sponsored_campaign_requests set is_enabled=true where id='99710000-0000-0000-0000-000000000001';
  raise exception 'Expected sponsored campaign publication check to reject activation';
 exception when check_violation then null;
 end;
 begin
  update public.sponsored_campaign_config set request_enabled=true where singleton=true;
  raise exception 'Expected sponsored request flag check to reject activation';
 exception when check_violation then null;
 end;
 begin
  update public.sponsored_campaign_config set payment_enabled=true where singleton=true;
  raise exception 'Expected sponsored payment flag check to reject activation';
 exception when check_violation then null;
 end;
end $block$;

do $block$
begin
 if to_regclass('public.sponsored_campaign_impressions') is not null
    or to_regclass('public.sponsored_campaign_click_events') is not null then
  raise exception 'Sponsored campaign impression/click tracking must not be created in this draft';
 end if;
end $block$;

rollback;
