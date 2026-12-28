-- Isolated disposable fixture for atomic PortPos IPN finalization tests.
\set ON_ERROR_STOP on
create extension if not exists pgcrypto;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;
create schema if not exists auth;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb
$$;
grant usage on schema public,auth to anon,authenticated,service_role;
grant execute on function auth.jwt() to anon,authenticated,service_role;

create table public.orders(
 id uuid primary key, status text not null default 'pending_payment'
);
create table public.payment_records(
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id),
 provider text not null, provider_reference text not null,
 amount_minor bigint not null, commission_minor bigint not null,
 currency char(3) not null, status text not null,
 unique(provider,provider_reference)
);
create table public.portpos_payment_attempts(
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id),
 provider_reference text not null unique,
 invoice_id text unique,
 amount_minor bigint not null,
 currency char(3) not null default 'BDT',
 status text not null,
 checkout_url text,
 provider_status text,
 failure_code text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 verified_at timestamptz,
 constraint portpos_attempt_verified_metadata_check
   check(status<>'verified' or (invoice_id is not null and verified_at is not null))
);
create unique index portpos_attempt_one_active_per_order_idx
 on public.portpos_payment_attempts(order_id)
 where status in ('creating','pending','needs_review');

insert into public.orders(id) values
 ('81000000-0000-0000-0000-000000000001'),
 ('81000000-0000-0000-0000-000000000002'),
 ('81000000-0000-0000-0000-000000000003');
insert into public.portpos_payment_attempts(id,order_id,provider_reference,invoice_id,amount_minor,status) values
 ('83000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000001','TH-ATOMIC-1','portpos-invoice-atomic-1',1250,'pending'),
 ('83000000-0000-0000-0000-000000000002','81000000-0000-0000-0000-000000000002','TH-ATOMIC-2','portpos-invoice-atomic-2',2500,'pending'),
 ('83000000-0000-0000-0000-000000000003','81000000-0000-0000-0000-000000000003','force-fail','portpos-invoice-atomic-3',3750,'pending');

-- Stand-in for the already-live ledger/payment RPC. Its writes participate in
-- the caller's transaction, allowing this fixture to test wrapper atomicity.
create or replace function public.record_verified_order_payment(
 p_order_id uuid,p_provider text,p_provider_reference text,
 p_amount_minor bigint,p_commission_minor bigint,p_currency text
) returns uuid
language plpgsql security definer set search_path=''
as $$
declare v_id uuid;
begin
 if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
   raise exception 'Trusted payment backend required';
 end if;
 if p_provider_reference='portpos-invoice-atomic-3' then raise exception 'simulated ledger posting failure'; end if;
 insert into public.payment_records(order_id,provider,provider_reference,amount_minor,commission_minor,currency,status)
 values(p_order_id,p_provider,p_provider_reference,p_amount_minor,p_commission_minor,p_currency,'verified')
 on conflict(provider,provider_reference) do nothing;
 select id into v_id from public.payment_records
  where provider=p_provider and provider_reference=p_provider_reference;
 update public.orders set status='paid' where id=p_order_id;
 return v_id;
end
$$;
revoke all on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text) from public,anon,authenticated;
grant execute on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text) to service_role;

grant select on public.orders,public.payment_records,public.portpos_payment_attempts to service_role;

-- Fourth fixture is used by the multi-session duplicate-IPN race test.
insert into public.orders(id) values ('81000000-0000-0000-0000-000000000004');
insert into public.portpos_payment_attempts(id,order_id,provider_reference,invoice_id,amount_minor,status) values
 ('83000000-0000-0000-0000-000000000004','81000000-0000-0000-0000-000000000004','TH-ATOMIC-RACE','portpos-invoice-atomic-race',4800,'pending');

create or replace function public.test_delay_atomic_ipn_insert()
returns trigger language plpgsql set search_path=''
as $$
begin
 if new.order_id='81000000-0000-0000-0000-000000000004' then
   perform pg_sleep(1);
 end if;
 return new;
end
$$;
create trigger test_delay_atomic_ipn_insert
before insert on public.payment_records
for each row execute function public.test_delay_atomic_ipn_insert();
