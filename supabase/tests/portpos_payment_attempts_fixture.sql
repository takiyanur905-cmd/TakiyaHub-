-- Minimal disposable fixture for the PortPos payment-attempt SQL contract.
-- Never run against a hosted database.
\set ON_ERROR_STOP on
create extension if not exists pgcrypto;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;
grant usage on schema public to anon, authenticated, service_role;
create table public.orders (
  id uuid primary key,
  order_number text not null unique,
  customer_id uuid not null,
  status text not null default 'pending_payment',
  currency char(3) not null default 'BDT',
  total_minor bigint not null
);
insert into public.orders(id,order_number,customer_id,total_minor) values
 ('81000000-0000-0000-0000-000000000001','TH-CI-PORTPOS-1','82000000-0000-0000-0000-000000000001',1250),
 ('81000000-0000-0000-0000-000000000002','TH-CI-PORTPOS-2','82000000-0000-0000-0000-000000000001',2500);
