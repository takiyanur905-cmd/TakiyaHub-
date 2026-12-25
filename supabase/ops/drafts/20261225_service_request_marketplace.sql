-- Service request and quote workflow. No order, payment, commission or ledger mutation.
begin;

create table if not exists public.service_requests (
 id uuid primary key default gen_random_uuid(),
 product_id uuid references public.products(id) on delete set null,
 customer_id uuid references public.profiles(id) on delete set null,
 seller_id uuid references public.profiles(id) on delete set null,
 product_title_snapshot text not null check (length(trim(product_title_snapshot)) between 2 and 160),
 product_price_snapshot_minor bigint not null check (product_price_snapshot_minor between 0 and 9000000000000000),
 currency text not null default 'BDT' check (currency='BDT'),
 request_text text not null check (length(trim(request_text)) between 20 and 3000),
 status text not null default 'submitted'
  check (status in ('submitted','quoted','quote_accepted','quote_declined','declined','withdrawn','archived')),
 quoted_price_minor bigint check (quoted_price_minor is null or quoted_price_minor between 1 and 9000000000000000),
 seller_response text check (seller_response is null or length(trim(seller_response)) between 10 and 2000),
 idempotency_key uuid not null,
 seller_responded_at timestamptz,
 customer_decided_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(customer_id,idempotency_key)
);
create index if not exists service_requests_customer_status_idx
 on public.service_requests(customer_id,status,created_at desc);
create index if not exists service_requests_seller_status_idx
 on public.service_requests(seller_id,status,created_at desc);
create index if not exists service_requests_product_created_idx
 on public.service_requests(product_id,created_at desc);

alter table public.service_requests enable row level security;
revoke all on public.service_requests from public,anon,authenticated;
grant all on public.service_requests to service_role;

drop trigger if exists service_requests_set_updated_at on public.service_requests;
create trigger service_requests_set_updated_at before update on public.service_requests
for each row execute function public.set_updated_at();

create or replace function public.create_service_request(
 p_product_id uuid,p_request_text text,p_idempotency_key uuid
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_seller uuid; v_title text; v_price bigint; v_currency text; v_existing public.service_requests%rowtype; v_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then
  raise exception 'Active customer account required';
 end if;
 if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
 if length(trim(coalesce(p_request_text,''))) not between 20 and 3000 then raise exception 'Request details must be 20 to 3000 characters'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text,0));
 select * into v_existing from public.service_requests
  where customer_id=auth.uid() and idempotency_key=p_idempotency_key;
 if found then
  if v_existing.product_id is distinct from p_product_id or v_existing.request_text is distinct from trim(p_request_text) then
   raise exception 'Idempotency key was already used for a different service request';
  end if;
  return v_existing.id;
 end if;
 select p.seller_id,p.title,p.price_minor,p.currency
  into v_seller,v_title,v_price,v_currency
  from public.products p join public.profiles s on s.id=p.seller_id
  where p.id=p_product_id and p.delivery_type='service' and p.status='published'
   and s.role='seller' and s.is_active=true;
 if not found then raise exception 'Published service from an active seller not found'; end if;
 if v_seller=auth.uid() then raise exception 'You cannot request your own service'; end if;
 insert into public.service_requests(product_id,customer_id,seller_id,product_title_snapshot,
  product_price_snapshot_minor,currency,request_text,idempotency_key)
 values(p_product_id,auth.uid(),v_seller,v_title,v_price,coalesce(v_currency,'BDT'),trim(p_request_text),p_idempotency_key)
 returning id into v_id;
 return v_id;
end $$;
revoke all on function public.create_service_request(uuid,text,uuid) from public,anon;
grant execute on function public.create_service_request(uuid,text,uuid) to authenticated;

create or replace function public.get_my_service_requests()
returns table(
 id uuid,product_id uuid,product_title_snapshot text,product_price_snapshot_minor bigint,
 currency text,request_text text,status text,quoted_price_minor bigint,seller_response text,
 created_at timestamptz,updated_at timestamptz
) language plpgsql stable security definer set search_path=''
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
  return;
 end if;
 return query
 select r.id,r.product_id,r.product_title_snapshot,r.product_price_snapshot_minor,r.currency,
  r.request_text,r.status,r.quoted_price_minor,r.seller_response,r.created_at,r.updated_at
 from public.service_requests r
 where r.customer_id=auth.uid() or r.seller_id=auth.uid()
 order by r.created_at desc;
end $$;
revoke all on function public.get_my_service_requests() from public,anon;
grant execute on function public.get_my_service_requests() to authenticated;

create or replace function public.admin_list_service_requests()
returns table(
 id uuid,product_id uuid,product_title_snapshot text,customer_id uuid,seller_id uuid,
 request_text text,status text,quoted_price_minor bigint,seller_response text,created_at timestamptz
) language plpgsql stable security definer set search_path=''
as $$
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 return query
 select r.id,r.product_id,r.product_title_snapshot,r.customer_id,r.seller_id,
  r.request_text,r.status,r.quoted_price_minor,r.seller_response,r.created_at
 from public.service_requests r order by r.created_at desc;
end $$;
revoke all on function public.admin_list_service_requests() from public,anon;
grant execute on function public.admin_list_service_requests() to authenticated;

create or replace function public.respond_service_request(
 p_request_id uuid,p_quote_minor bigint,p_response text
) returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where id=auth.uid() and role='seller' and is_active=true) then
  raise exception 'Active seller account required';
 end if;
 if p_quote_minor is null or p_quote_minor not between 1 and 9000000000000000 then raise exception 'Invalid service quote'; end if;
 if length(trim(coalesce(p_response,''))) not between 10 and 2000 then raise exception 'Seller response must be 10 to 2000 characters'; end if;
 update public.service_requests set status='quoted',quoted_price_minor=p_quote_minor,
  seller_response=trim(p_response),seller_responded_at=now(),customer_decided_at=null
 where id=p_request_id and seller_id=auth.uid() and status='submitted';
 if not found then raise exception 'Submitted service request not found for this seller'; end if;
 return true;
end $$;
revoke all on function public.respond_service_request(uuid,bigint,text) from public,anon;
grant execute on function public.respond_service_request(uuid,bigint,text) to authenticated;

create or replace function public.decline_service_request(p_request_id uuid,p_reason text)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where id=auth.uid() and role='seller' and is_active=true) then
  raise exception 'Active seller account required';
 end if;
 if length(trim(coalesce(p_reason,''))) not between 10 and 1000 then raise exception 'Decline reason must be 10 to 1000 characters'; end if;
 update public.service_requests set status='declined',seller_response=trim(p_reason),seller_responded_at=now()
 where id=p_request_id and seller_id=auth.uid() and status='submitted';
 if not found then raise exception 'Submitted service request not found for this seller'; end if;
 return true;
end $$;
revoke all on function public.decline_service_request(uuid,text) from public,anon;
grant execute on function public.decline_service_request(uuid,text) to authenticated;

create or replace function public.decide_service_request(p_request_id uuid,p_accept boolean)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then
  raise exception 'Active customer account required';
 end if;
 if p_accept is null then raise exception 'Quote decision required'; end if;
 update public.service_requests set status=case when p_accept then 'quote_accepted' else 'quote_declined' end,
  customer_decided_at=now()
 where id=p_request_id and customer_id=auth.uid() and status='quoted';
 if not found then raise exception 'Quoted service request not found for this customer'; end if;
 return true;
end $$;
revoke all on function public.decide_service_request(uuid,boolean) from public,anon;
grant execute on function public.decide_service_request(uuid,boolean) to authenticated;

create or replace function public.withdraw_service_request(p_request_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then
  raise exception 'Active customer account required';
 end if;
 update public.service_requests set status='withdrawn'
 where id=p_request_id and customer_id=auth.uid() and status in ('submitted','quoted');
 if not found then raise exception 'Open service request not found for this customer'; end if;
 return true;
end $$;
revoke all on function public.withdraw_service_request(uuid) from public,anon;
grant execute on function public.withdraw_service_request(uuid) to authenticated;

-- Account deletion anonymizes request text and removes participant references.
create or replace function public.service_requests_anonymize_profile(p_user_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
begin
 update public.service_requests set
  customer_id=case when customer_id=p_user_id then null else customer_id end,
  seller_id=case when seller_id=p_user_id then null else seller_id end,
  request_text='[Service request content removed after account erasure]',
  seller_response=null,quoted_price_minor=null,status='archived',updated_at=now()
 where customer_id=p_user_id or seller_id=p_user_id;
end $$;
revoke all on function public.service_requests_anonymize_profile(uuid) from public,anon,authenticated;
grant execute on function public.service_requests_anonymize_profile(uuid) to service_role;

create or replace function public.service_requests_before_profile_delete()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 perform public.service_requests_anonymize_profile(old.id);
 return old;
end $$;
revoke all on function public.service_requests_before_profile_delete() from public,anon,authenticated,service_role;
drop trigger if exists service_requests_anonymize_deleted_profile on public.profiles;
create trigger service_requests_anonymize_deleted_profile before delete on public.profiles
for each row execute function public.service_requests_before_profile_delete();

commit;
