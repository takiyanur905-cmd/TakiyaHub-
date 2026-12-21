-- Disposable CI fixture only. Never run against a hosted TakiyaHub database.
create extension if not exists pgcrypto;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create type public.account_role as enum ('customer','seller','admin');
create table public.profiles(id uuid primary key,role public.account_role not null,is_active boolean not null default true);
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='admin' and p.is_active) $$;
-- Third finance identity is used only for the concurrent settlement race test.
create table public.seller_payout_requests(
 id uuid primary key default gen_random_uuid(),seller_id uuid not null references public.profiles(id),
 amount_minor bigint not null check(amount_minor>0),currency char(3) not null default 'BDT' check(currency='BDT'),
 status text not null default 'requested' check(status in ('requested','approved','rejected','paid','cancelled')),
 seller_note text check(seller_note is null or length(seller_note)<=500),
 admin_note text check(admin_note is null or length(admin_note)<=500),
 transfer_reference text unique,reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,paid_at timestamptz,created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create unique index seller_one_open_payout_request on public.seller_payout_requests(seller_id) where status in ('requested','approved');

-- Mirror the canonical Migration 009 seller-owned cancellation RPC in this
-- isolated fixture so ownership authorization is tested against real logic.
create or replace function public.cancel_seller_payout_request(p_request_id uuid)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.seller_payout_requests
     set status='cancelled',updated_at=now()
   where id=p_request_id and seller_id=auth.uid() and status='requested';
  get diagnostics v_count=row_count;
  return v_count=1;
end;
$$;
revoke all on function public.cancel_seller_payout_request(uuid) from public,anon;
grant execute on function public.cancel_seller_payout_request(uuid) to authenticated;

create table public.ledger_accounts(
 id uuid primary key default gen_random_uuid(),seller_id uuid references public.profiles(id),
 account_type text not null,is_active boolean not null default true,currency char(3) not null default 'BDT',code text
);
create table public.ledger_transactions(
 id uuid primary key default gen_random_uuid(),reference_type text not null,reference_id uuid,memo text not null,created_by uuid
);
create table public.ledger_entries(
 id uuid primary key default gen_random_uuid(),transaction_id uuid not null references public.ledger_transactions(id),
 account_id uuid not null references public.ledger_accounts(id),debit_minor bigint not null default 0,credit_minor bigint not null default 0
);
create or replace function public.ledger_transaction_is_balanced(p_id uuid) returns boolean language sql stable set search_path=''
as $$ select coalesce(sum(debit_minor),0)=coalesce(sum(credit_minor),0) and coalesce(sum(debit_minor),0)>0
 from public.ledger_entries where transaction_id=p_id $$;
grant usage on schema public,auth to authenticated,anon;
grant execute on function auth.uid() to public;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.ledger_transaction_is_balanced(uuid) to authenticated;
grant select,insert,update,delete on all tables in schema public to authenticated;
