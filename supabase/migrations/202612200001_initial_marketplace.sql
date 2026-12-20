-- TakiyaHub initial database foundation
-- Apply in Supabase SQL Editor only after reviewing the project settings.
-- No payment provider, payout, or secret key is configured by this migration.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  phone text,
  role text not null default 'customer' check (role in ('customer','seller','admin')),
  account_status text not null default 'active' check (account_status in ('active','suspended','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.seller_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  business_name text not null,
  description text not null default '',
  contact_phone text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewer_id uuid references public.profiles(id),
  review_note text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.profiles(id),
  title text not null,
  description text not null default '',
  category text not null,
  price_minor bigint not null check (price_minor >= 0),
  currency char(3) not null default 'BDT',
  delivery_type text not null default 'digital' check (delivery_type in ('digital','service')),
  file_object_path text,
  status text not null default 'pending' check (status in ('draft','pending','approved','rejected','archived')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  buyer_id uuid not null references public.profiles(id),
  order_number text not null unique default ('TH-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))),
  currency char(3) not null default 'BDT',
  subtotal_minor bigint not null check (subtotal_minor >= 0),
  commission_minor bigint not null default 0 check (commission_minor >= 0),
  seller_due_minor bigint not null check (seller_due_minor >= 0),
  status text not null default 'pending' check (status in ('pending','paid','fulfilled','cancelled','refunded','partially_refunded')),
  payment_status text not null default 'unpaid' check (payment_status in ('unpaid','pending','paid','failed','refunded')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (commission_minor + seller_due_minor = subtotal_minor)
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid not null references public.products(id),
  seller_id uuid not null references public.profiles(id),
  title_snapshot text not null,
  unit_price_minor bigint not null check (unit_price_minor >= 0),
  quantity integer not null check (quantity > 0),
  line_total_minor bigint not null check (line_total_minor = unit_price_minor * quantity),
  delivery_status text not null default 'pending' check (delivery_status in ('pending','available','delivered','revoked'))
);

create table if not exists public.ledger_accounts (
  id smallint generated always as identity primary key,
  code text not null unique,
  name text not null,
  account_type text not null check (account_type in ('asset','liability','income','expense','equity')),
  active boolean not null default true
);

insert into public.ledger_accounts(code,name,account_type) values
 ('1000','Payment clearing','asset'),
 ('2000','Seller payable','liability'),
 ('2100','Customer refund payable','liability'),
 ('4000','Platform commission revenue','income'),
 ('5000','Refund expense','expense')
on conflict (code) do nothing;

create table if not exists public.ledger_transactions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  reference text not null unique,
  description text not null,
  currency char(3) not null default 'BDT',
  posted_at timestamptz not null default now(),
  created_by uuid references public.profiles(id)
);

create table if not exists public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.ledger_transactions(id) on delete restrict,
  account_id smallint not null references public.ledger_accounts(id),
  debit_minor bigint not null default 0 check (debit_minor >= 0),
  credit_minor bigint not null default 0 check (credit_minor >= 0),
  check ((debit_minor > 0 and credit_minor = 0) or (credit_minor > 0 and debit_minor = 0))
);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists seller_applications_user_idx on public.seller_applications(user_id, created_at desc);
create index if not exists products_seller_status_idx on public.products(seller_id, status);
create index if not exists products_public_idx on public.products(status, created_at desc);
create index if not exists orders_buyer_idx on public.orders(buyer_id, created_at desc);
create index if not exists order_items_order_idx on public.order_items(order_id);
create index if not exists ledger_entries_tx_idx on public.ledger_entries(transaction_id);

-- A user's own profile updates must never grant them a role or reactivate a suspended account.
create or replace function public.protect_profile_privileges()
returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null and auth.uid() = old.id then
    if new.role is distinct from old.role or new.account_status is distinct from old.account_status then
      raise exception 'Role and account status can only be changed by an administrator';
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists profiles_protect_privileges on public.profiles;
create trigger profiles_protect_privileges before update on public.profiles
for each row execute function public.protect_profile_privileges();

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.account_status = 'active');
$$;

alter table public.profiles enable row level security;
alter table public.seller_applications enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.ledger_accounts enable row level security;
alter table public.ledger_transactions enable row level security;
alter table public.ledger_entries enable row level security;
alter table public.audit_logs enable row level security;

drop policy if exists profiles_select_self_or_admin on public.profiles;
create policy profiles_select_self_or_admin on public.profiles for select to authenticated
using (id = auth.uid() or public.is_admin());
drop policy if exists profiles_update_self_or_admin on public.profiles;
create policy profiles_update_self_or_admin on public.profiles for update to authenticated
using (id = auth.uid() or public.is_admin())
with check (id = auth.uid() or public.is_admin());
drop policy if exists profiles_insert_self on public.profiles;
create policy profiles_insert_self on public.profiles for insert to authenticated
with check (id = auth.uid() and role = 'customer' and account_status = 'active');

drop policy if exists seller_applications_select_owner_admin on public.seller_applications;
create policy seller_applications_select_owner_admin on public.seller_applications for select to authenticated
using (user_id = auth.uid() or public.is_admin());
drop policy if exists seller_applications_insert_owner on public.seller_applications;
create policy seller_applications_insert_owner on public.seller_applications for insert to authenticated
with check (user_id = auth.uid() and status = 'pending' and reviewer_id is null and reviewed_at is null);
drop policy if exists seller_applications_admin_update on public.seller_applications;
create policy seller_applications_admin_update on public.seller_applications for update to authenticated
using (public.is_admin()) with check (public.is_admin());

drop policy if exists products_public_approved on public.products;
create policy products_public_approved on public.products for select to anon, authenticated
using (status = 'approved' or seller_id = auth.uid() or public.is_admin());
drop policy if exists products_seller_insert on public.products;
create policy products_seller_insert on public.products for insert to authenticated
with check (seller_id = auth.uid() and status in ('draft','pending'));
drop policy if exists products_seller_update_draft on public.products;
create policy products_seller_update_draft on public.products for update to authenticated
using ((seller_id = auth.uid() and status in ('draft','rejected')) or public.is_admin())
with check ((seller_id = auth.uid() and status in ('draft','pending','rejected')) or public.is_admin());

drop policy if exists orders_buyer_or_admin_select on public.orders;
create policy orders_buyer_or_admin_select on public.orders for select to authenticated
using (buyer_id = auth.uid() or public.is_admin());
drop policy if exists order_items_buyer_or_admin_select on public.order_items;
create policy order_items_buyer_or_admin_select on public.order_items for select to authenticated
using (exists(select 1 from public.orders o where o.id = order_id and (o.buyer_id = auth.uid() or public.is_admin())));

drop policy if exists ledger_accounts_admin_only on public.ledger_accounts;
create policy ledger_accounts_admin_only on public.ledger_accounts for all to authenticated
using (public.is_admin()) with check (public.is_admin());
drop policy if exists ledger_transactions_admin_only on public.ledger_transactions;
create policy ledger_transactions_admin_only on public.ledger_transactions for all to authenticated
using (public.is_admin()) with check (public.is_admin());
drop policy if exists ledger_entries_admin_only on public.ledger_entries;
create policy ledger_entries_admin_only on public.ledger_entries for all to authenticated
using (public.is_admin()) with check (public.is_admin());
drop policy if exists audit_logs_admin_only on public.audit_logs;
create policy audit_logs_admin_only on public.audit_logs for select to authenticated
using (public.is_admin());
drop policy if exists audit_logs_admin_insert on public.audit_logs;
create policy audit_logs_admin_insert on public.audit_logs for insert to authenticated
with check (public.is_admin());

-- Intentionally no client-side write policies for orders, payments, ledger posting, refunds or payouts.
-- Those operations must be implemented as validated server-side RPCs/webhooks in a later migration.
