\set ON_ERROR_STOP on
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;
create schema if not exists auth;
create or replace function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role',true),''),'')
$$;
grant usage on schema public,auth to anon,authenticated,service_role;
grant execute on function auth.role() to anon,authenticated,service_role;
do $$ begin
  create type public.account_role as enum ('customer','seller','admin');
exception when duplicate_object then null; end $$;

create table public.profiles(id uuid primary key,role public.account_role not null,is_active boolean not null);
create table public.orders(
 id uuid primary key, customer_id uuid not null references public.profiles(id),
 status text not null, currency char(3) not null, total_minor bigint not null
);
create table public.payment_records(
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id),
 provider text not null,provider_reference text not null,
 amount_minor bigint not null,currency char(3) not null,status text not null,
 unique(provider,provider_reference)
);
create unique index payment_records_one_verified_per_order
 on public.payment_records(order_id) where status='verified';

create or replace function public.record_verified_order_payment(
 p_order_id uuid,p_provider text,p_provider_reference text,
 p_amount_minor bigint,p_commission_minor bigint,p_currency text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_order public.orders%rowtype; v_id uuid;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'service role only'; end if;
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or v_order.status<>'pending_payment' or v_order.total_minor<>p_amount_minor
   or v_order.currency<>p_currency then raise exception 'order mismatch'; end if;
 if p_provider_reference='TX-ROLLBACK' then raise exception 'simulated ledger failure'; end if;
 if p_order_id='92000000-0000-0000-0000-000000000004' then perform pg_sleep(1); end if;
 insert into public.payment_records(order_id,provider,provider_reference,amount_minor,currency,status)
 values(p_order_id,p_provider,p_provider_reference,p_amount_minor,p_currency,'verified')
 returning id into v_id;
 update public.orders set status='paid' where id=p_order_id;
 return v_id;
end $$;
revoke all on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text) from public,anon,authenticated;
grant execute on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text) to service_role;

insert into public.profiles values
 ('91000000-0000-0000-0000-000000000001','customer',true),
 ('91000000-0000-0000-0000-000000000002','customer',true),
 ('91000000-0000-0000-0000-000000000003','admin',true),
 ('91000000-0000-0000-0000-000000000004','admin',false),
 ('91000000-0000-0000-0000-000000000005','admin',true);
insert into public.orders values
 ('92000000-0000-0000-0000-000000000001','91000000-0000-0000-0000-000000000001','pending_payment','BDT',9900),
 ('92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000002','pending_payment','BDT',15000),
 ('92000000-0000-0000-0000-000000000003','91000000-0000-0000-0000-000000000001','pending_payment','BDT',5000),
 ('92000000-0000-0000-0000-000000000004','91000000-0000-0000-0000-000000000002','pending_payment','BDT',12000);
