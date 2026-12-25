-- DRAFT ONLY — do not apply to hosted Supabase or production.
-- Apply only in disposable PostgreSQL/staging after schema review and approval.
-- Draft PortPos invoice lifecycle. This SQL is not part of active migrations.
-- It records provider invoice attempts without trusting browser payment claims.
-- Payment confirmation must still pass PortPos server-to-server IPN validation
-- before record_verified_order_payment() is called by service_role.

begin;

create table if not exists public.portpos_payment_attempts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  provider_reference text not null unique check (length(trim(provider_reference)) between 3 and 100),
  invoice_id text unique check (invoice_id is null or length(trim(invoice_id)) between 3 and 100),
  amount_minor bigint not null check (amount_minor > 0),
  currency char(3) not null default 'BDT' check (currency = 'BDT'),
  status text not null default 'creating'
    check (status in ('creating','pending','verified','failed','expired','needs_review')),
  checkout_url text,
  provider_status text,
  failure_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  verified_at timestamptz,
  constraint portpos_attempt_verified_metadata_check check (
    status <> 'verified' or (invoice_id is not null and verified_at is not null)
  )
);

create unique index if not exists portpos_attempt_one_active_per_order_idx
  on public.portpos_payment_attempts(order_id)
  where status in ('creating','pending','needs_review');

create index if not exists portpos_attempt_order_created_idx
  on public.portpos_payment_attempts(order_id, created_at desc);
create index if not exists portpos_attempt_pending_invoice_idx
  on public.portpos_payment_attempts(invoice_id)
  where status in ('creating','pending');

alter table public.portpos_payment_attempts enable row level security;
revoke all on public.portpos_payment_attempts from public, anon, authenticated;
grant all on public.portpos_payment_attempts to service_role;

comment on table public.portpos_payment_attempts is
  'Server-only PortPos invoice attempts. Never accept browser claims as proof of payment.';

commit;
