-- Disposable integration fixture for the real Seller NET accounting RPC and PortPos finalizer.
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

create table public.profiles(id uuid primary key);
create table public.orders(
 id uuid primary key, order_number text not null unique, customer_id uuid not null,
 status text not null default 'pending_payment', currency char(3) not null default 'BDT',
 subtotal_minor bigint not null check(subtotal_minor>=0),
 commission_minor bigint not null default 0 check(commission_minor>=0),
 total_minor bigint not null check(total_minor>=0), updated_at timestamptz not null default now()
);
create table public.order_items(
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id),
 product_id uuid not null, seller_id uuid not null references public.profiles(id),
 product_title_snapshot text not null, unit_price_minor bigint not null,
 quantity integer not null, line_total_minor bigint not null
);
create table public.ledger_accounts(
 id uuid primary key default gen_random_uuid(), code text not null unique, name text not null,
 account_type text not null, currency char(3) not null default 'BDT',
 is_active boolean not null default true, seller_id uuid references public.profiles(id)
);
create unique index ledger_accounts_one_seller_payable_idx
 on public.ledger_accounts(seller_id) where seller_id is not null;
create table public.ledger_transactions(
 id uuid primary key default gen_random_uuid(), reference_type text not null,
 reference_id uuid, memo text not null, created_by uuid,
 created_at timestamptz not null default now()
);
create table public.ledger_entries(
 id uuid primary key default gen_random_uuid(),
 transaction_id uuid not null references public.ledger_transactions(id),
 account_id uuid not null references public.ledger_accounts(id),
 debit_minor bigint not null default 0 check(debit_minor>=0),
 credit_minor bigint not null default 0 check(credit_minor>=0),
 check((debit_minor>0 and credit_minor=0) or (credit_minor>0 and debit_minor=0))
);
create or replace function public.ledger_transaction_is_balanced(p_transaction_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select coalesce(sum(debit_minor),0)=coalesce(sum(credit_minor),0)
 from public.ledger_entries where transaction_id=p_transaction_id
$$;

create table public.payment_records(
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id) on delete restrict,
 provider text not null, provider_reference text not null, amount_minor bigint not null,
 currency char(3) not null default 'BDT', status text not null default 'verified',
 verified_at timestamptz not null default now(), created_at timestamptz not null default now(),
 unique(provider,provider_reference)
);
create unique index payment_records_one_verified_per_order
 on public.payment_records(order_id) where status='verified';
create table public.portpos_payment_attempts(
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id),
 provider_reference text not null unique, invoice_id text unique, amount_minor bigint not null,
 currency char(3) not null default 'BDT', status text not null, checkout_url text,
 provider_status text, failure_code text, created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), verified_at timestamptz,
 constraint portpos_attempt_verified_metadata_check
 check(status<>'verified' or (invoice_id is not null and verified_at is not null))
);
create unique index portpos_attempt_one_active_per_order_idx
 on public.portpos_payment_attempts(order_id)
 where status in ('creating','pending','needs_review');

insert into public.profiles(id) values('00000000-0000-0000-0000-000000000001');
insert into public.ledger_accounts(code,name,account_type,currency)
values('1000','Payment Clearing','asset','BDT');
insert into public.orders(id,order_number,customer_id,status,currency,subtotal_minor,commission_minor,total_minor) values
 ('81000000-0000-0000-0000-000000000001','TH-ATOMIC-1','00000000-0000-0000-0000-000000000004','pending_payment','BDT',1250,0,1250),
 ('81000000-0000-0000-0000-000000000002','TH-ATOMIC-2','00000000-0000-0000-0000-000000000004','pending_payment','BDT',2500,0,2500),
 ('81000000-0000-0000-0000-000000000003','TH-ATOMIC-3','00000000-0000-0000-0000-000000000004','pending_payment','BDT',3750,0,3750),
 ('81000000-0000-0000-0000-000000000004','TH-ATOMIC-RACE','00000000-0000-0000-0000-000000000004','pending_payment','BDT',4800,0,4800);
insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor) values
 ('81000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','Test product 1',1250,1,1250),
 ('81000000-0000-0000-0000-000000000002','82000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001','Test product 2',2500,1,2500),
 ('81000000-0000-0000-0000-000000000003','82000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000001','Test product 3',3750,1,3750),
 ('81000000-0000-0000-0000-000000000004','82000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000001','Test race product',4800,1,4800);
insert into public.portpos_payment_attempts(id,order_id,provider_reference,invoice_id,amount_minor,status) values
 ('83000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000001','TH-ATOMIC-1','portpos-invoice-atomic-1',1250,'pending'),
 ('83000000-0000-0000-0000-000000000002','81000000-0000-0000-0000-000000000002','TH-ATOMIC-2','portpos-invoice-atomic-2',2500,'pending'),
 ('83000000-0000-0000-0000-000000000003','81000000-0000-0000-0000-000000000003','force-fail','portpos-invoice-atomic-3',3750,'pending'),
 ('83000000-0000-0000-0000-000000000004','81000000-0000-0000-0000-000000000004','TH-ATOMIC-RACE','portpos-invoice-atomic-race',4800,'pending');

create or replace function public.test_fail_atomic_ipn_insert()
returns trigger language plpgsql set search_path=''
as $$
begin
 if new.provider_reference='portpos-invoice-atomic-3' then raise exception 'simulated ledger posting failure'; end if;
 return new;
end
$$;
create trigger test_fail_atomic_ipn_insert before insert on public.payment_records
for each row execute function public.test_fail_atomic_ipn_insert();

create or replace function public.test_delay_atomic_ipn_insert()
returns trigger language plpgsql set search_path=''
as $$
begin
 if new.order_id='81000000-0000-0000-0000-000000000004' then perform pg_sleep(1); end if;
 return new;
end
$$;
create trigger test_delay_atomic_ipn_insert before insert on public.payment_records
for each row execute function public.test_delay_atomic_ipn_insert();

grant select on public.orders,public.order_items,public.profiles,public.payment_records,
 public.portpos_payment_attempts,public.ledger_accounts,public.ledger_transactions,public.ledger_entries
 to service_role;
