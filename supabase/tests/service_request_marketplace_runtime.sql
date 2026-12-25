\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99300000-0000-0000-0000-000000000001','{"display_name":"Service Request Customer"}'),
 ('99300000-0000-0000-0000-000000000002','{"display_name":"Service Request Seller"}'),
 ('99300000-0000-0000-0000-000000000003','{"display_name":"Service Request Admin"}'),
 ('99300000-0000-0000-0000-000000000004','{"display_name":"Other Service Customer"}'),
 ('99300000-0000-0000-0000-000000000005','{"display_name":"Other Service Seller"}')
on conflict(id) do nothing;
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='seller' where id in ('99300000-0000-0000-0000-000000000002','99300000-0000-0000-0000-000000000005');
update public.profiles set role='admin' where id='99300000-0000-0000-0000-000000000003';
alter table public.profiles enable trigger guard_profile_update_takiyahub;

insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status,published_at)
values
 ('99400000-0000-0000-0000-000000000001','99300000-0000-0000-0000-000000000002',
  'Custom logo design','custom-logo-design','Professional custom logo design',
  'A service listing used only by the disposable service request Release Gate.','design',800000,'BDT','service','published',now()),
 ('99400000-0000-0000-0000-000000000002','99300000-0000-0000-0000-000000000002',
  'Digital icon pack','digital-icon-pack','A digital product fixture',
  'A digital product used to verify service request type restrictions.','digital',80000,'BDT','digital_file','published',now());

select set_config('test.orders_before',(select count(*)::text from public.orders),true);
select set_config('test.ledger_before',(select count(*)::text from public.ledger_transactions),true);

do $acl$
begin
 if has_table_privilege('authenticated','public.service_requests','SELECT')
  or has_table_privilege('authenticated','public.service_requests','INSERT')
  or has_table_privilege('authenticated','public.service_requests','UPDATE')
  or has_table_privilege('anon','public.service_requests','SELECT') then
  raise exception 'Service request table must not be directly accessible by clients';
 end if;
 if has_function_privilege('anon','public.create_service_request(uuid,text,uuid)','EXECUTE')
  or not has_function_privilege('authenticated','public.create_service_request(uuid,text,uuid)','EXECUTE')
  or not has_function_privilege('authenticated','public.get_my_service_requests()','EXECUTE') then
  raise exception 'Service request RPC ACLs are not least-privilege';
 end if;
 if has_function_privilege('authenticated','public.service_requests_anonymize_profile(uuid)','EXECUTE')
  or not has_function_privilege('service_role','public.service_requests_anonymize_profile(uuid)','EXECUTE') then
  raise exception 'Service request erasure helper must be service-role-only';
 end if;
end $acl$;

-- Customer creates a request and can safely retry with the same idempotency key.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000001',true);
select set_config('test.service_request_id',public.create_service_request(
 '99400000-0000-0000-0000-000000000001','I need a custom logo for a small local bakery and would like to discuss the design scope.',
 '99500000-0000-0000-0000-000000000001')::text,true);
do $customer$
declare v_first uuid; v_retry uuid;
begin
 if (select count(*) from public.get_my_service_requests())<>1 then
  raise exception 'Customer cannot read their own service request';
 end if;
 v_first:=current_setting('test.service_request_id')::uuid;
 v_retry:=public.create_service_request('99400000-0000-0000-0000-000000000001',
  'I need a custom logo for a small local bakery and would like to discuss the design scope.',
  '99500000-0000-0000-0000-000000000001');
 if v_first is distinct from v_retry then raise exception 'Idempotent service request retry created a duplicate'; end if;
 begin
  perform public.create_service_request('99400000-0000-0000-0000-000000000001',
   'A changed request payload must not reuse the previous idempotency key.',
   '99500000-0000-0000-0000-000000000001');
  raise exception 'Changed service request payload unexpectedly reused an idempotency key';
 exception when raise_exception then
  if sqlerrm='Changed service request payload unexpectedly reused an idempotency key' then raise; end if;
 end;
 begin
  perform public.create_service_request('99400000-0000-0000-0000-000000000002',
   'A digital product must not accept a service request.',
   '99500000-0000-0000-0000-000000000002');
  raise exception 'Digital product unexpectedly accepted a service request';
 exception when raise_exception then
  if sqlerrm='Digital product unexpectedly accepted a service request' then raise; end if;
 end;
 begin
  perform public.admin_list_service_requests();
  raise exception 'Customer unexpectedly accessed Admin service request queue';
 exception when raise_exception then
  if sqlerrm='Customer unexpectedly accessed Admin service request queue' then raise; end if;
 end;
end $customer$;
reset role;

-- Seller can read only assigned requests and submit a quote.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000002',true);
do $seller$
begin
 if (select count(*) from public.get_my_service_requests())<>1 then
  raise exception 'Service owner cannot read incoming request';
 end if;
 perform public.respond_service_request(current_setting('test.service_request_id')::uuid,650000,
  'I can deliver the requested logo concept with two revisions.');
end $seller$;
reset role;

-- A different active seller cannot quote another seller's request.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000005',true);
do $other_seller$
begin
 if (select count(*) from public.get_my_service_requests())<>0 then
  raise exception 'Unrelated seller can read another seller service request';
 end if;
 begin
  perform public.respond_service_request(current_setting('test.service_request_id')::uuid,650000,
   'An unrelated seller must not respond to this request.');
  raise exception 'Unrelated seller unexpectedly quoted another seller request';
 exception when raise_exception then
  if sqlerrm='Unrelated seller unexpectedly quoted another seller request' then raise; end if;
 end;
end $other_seller$;
reset role;

-- An unrelated customer cannot read the request or decide its quote.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000004',true);
do $other_customer$
begin
 if (select count(*) from public.get_my_service_requests())<>0 then
  raise exception 'Unrelated customer can read another customer service request';
 end if;
 begin
  perform public.decide_service_request(current_setting('test.service_request_id')::uuid,true);
  raise exception 'Unrelated customer unexpectedly decided another customer quote';
 exception when raise_exception then
  if sqlerrm='Unrelated customer unexpectedly decided another customer quote' then raise; end if;
 end;
end $other_customer$;
reset role;

-- Customer can accept a quote; no order, payment or ledger row is created.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000001',true);
do $decision$
begin
 if not exists(select 1 from public.get_my_service_requests()
   where id=current_setting('test.service_request_id')::uuid
    and status='quoted' and quoted_price_minor=650000) then
  raise exception 'Customer cannot see seller quote';
 end if;
 perform public.decide_service_request(current_setting('test.service_request_id')::uuid,true);
 if not exists(select 1 from public.get_my_service_requests()
   where id=current_setting('test.service_request_id')::uuid and status='quote_accepted') then
  raise exception 'Customer quote acceptance was not recorded';
 end if;
end $decision$;
reset role;

-- Admin can inspect requests; only Admin can access the oversight view.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99300000-0000-0000-0000-000000000003',true);
do $admin$
begin
 if (select count(*) from public.admin_list_service_requests())<>1 then
  raise exception 'Admin service request oversight queue is unavailable';
 end if;
end $admin$;
reset role;

-- Account erasure removes participant links and private request content.
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
select public.service_requests_anonymize_profile('99300000-0000-0000-0000-000000000001');
do $erasure$
begin
 if not exists(select 1 from public.service_requests where id=current_setting('test.service_request_id')::uuid
   and customer_id is null and status='archived'
   and request_text='[Service request content removed after account erasure]'
   and seller_response is null and quoted_price_minor is null) then
  raise exception 'Service request content was not anonymized after account erasure';
 end if;
end $erasure$;
reset role;

do $no_money$
begin
 if (select count(*) from public.orders)<>current_setting('test.orders_before')::bigint then
  raise exception 'Service request unexpectedly created an order';
 end if;
 if (select count(*) from public.ledger_transactions)<>current_setting('test.ledger_before')::bigint then
  raise exception 'Service request unexpectedly mutated the ledger';
 end if;
end $no_money$;

rollback;
select 'Service request marketplace: idempotency, role isolation, quotes, account erasure and no-money-movement checks passed' as result;
