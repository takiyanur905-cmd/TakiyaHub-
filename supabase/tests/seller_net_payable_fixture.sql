-- Isolated seller NET payable fixture; base tables/functions are disposable only.
\ir staging_payout_maker_checker_fixture.sql

alter table public.orders
  add column order_number text,
  add column feature_key text,
  add column status text not null default 'pending',
  add column currency char(3) not null default 'BDT',
  add column subtotal_paisa bigint not null default 10000,
  add column commission_paisa bigint not null default 0,
  add column total_paisa bigint not null default 10000,
  add column metadata jsonb not null default '{}'::jsonb,
  add column created_at timestamptz not null default now(),
  add column updated_at timestamptz not null default now(),
  add column checkout_key uuid;

alter table public.payments
  add column provider text not null default 'manual_test',
  add column provider_reference text,
  add column idempotency_key text not null default gen_random_uuid()::text,
  add column status text not null default 'submitted',
  add column evidence_uri text,
  add column reviewed_by uuid references auth.users(id),
  add column reviewed_at timestamptz,
  add column created_at timestamptz not null default now();

alter table public.commissions
  add column rate_bps integer,
  add column created_at timestamptz not null default now();
alter table public.commissions
  add constraint seller_net_commission_order_seller_unique unique(order_id,seller_id);

create table public.seller_profiles(
  user_id uuid primary key references auth.users(id),
  verification_status text not null
);

create table public.payment_reviews(
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.payments(id),
  decision text not null check(decision in ('approved','rejected')),
  reviewer_id uuid not null references auth.users(id),
  reason text not null,
  created_at timestamptz not null default now()
);
