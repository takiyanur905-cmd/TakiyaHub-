-- TakiyaHub core marketplace schema
-- Apply in Supabase SQL Editor only after reviewing the project and backing up data.
-- This migration does NOT enable real payments, payouts, or file delivery.

create extension if not exists pgcrypto;

do $$ begin
  create type public.account_role as enum ('customer','seller','admin');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.seller_application_status as enum ('pending','approved','rejected');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.listing_status as enum ('draft','pending_review','published','rejected','archived');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.order_status as enum ('pending_payment','paid','processing','completed','cancelled','refunded');
exception when duplicate_object then null; end $$;

create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = ''
as $$ begin new.updated_at = now(); return new; end $$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  phone text,
  role public.account_role not null default 'customer',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.seller_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  legal_name text not null,
  shop_name text not null,
  description text not null,
  contact_phone text not null,
  status public.seller_application_status not null default 'pending',
  reviewer_id uuid references public.profiles(id),
  review_note text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists seller_one_pending_application_per_user
on public.seller_applications(user_id) where status = 'pending';

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.profiles(id),
  title text not null check (length(trim(title)) between 3 and 160),
  slug text not null unique,
  summary text not null check (length(trim(summary)) between 10 and 500),
  description text not null,
  category text not null,
  price_minor bigint not null check (price_minor >= 0),
  currency char(3) not null default 'BDT',
  delivery_type text not null check (delivery_type in ('digital_file','service')),
  status public.listing_status not null default 'draft',
  rejection_note text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists products_public_catalog_idx
on public.products(status, category, created_at desc);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number text not null unique default ('TH-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))),
  customer_id uuid not null references public.profiles(id),
  status public.order_status not null default 'pending_payment',
  currency char(3) not null default 'BDT',
  subtotal_minor bigint not null check (subtotal_minor >= 0),
  commission_minor bigint not null default 0 check (commission_minor >= 0),
  total_minor bigint not null check (total_minor >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid not null references public.products(id),
  seller_id uuid not null references public.profiles(id),
  product_title_snapshot text not null,
  unit_price_minor bigint not null check (unit_price_minor >= 0),
  quantity integer not null default 1 check (quantity between 1 and 20),
  line_total_minor bigint not null check (line_total_minor >= 0),
  created_at timestamptz not null default now()
);

create index if not exists orders_customer_created_idx on public.orders(customer_id, created_at desc);
create index if not exists order_items_seller_idx on public.order_items(seller_id, order_id);

-- Ledger foundation: immutable balanced journal entries. No payout/payment integration is included.
create table if not exists public.ledger_accounts (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  account_type text not null check (account_type in ('asset','liability','income','expense','equity')),
  currency char(3) not null default 'BDT',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.ledger_transactions (
  id uuid primary key default gen_random_uuid(),
  reference_type text not null,
  reference_id uuid,
  memo text not null,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.ledger_transactions(id) on delete restrict,
  account_id uuid not null references public.ledger_accounts(id),
  debit_minor bigint not null default 0 check (debit_minor >= 0),
  credit_minor bigint not null default 0 check (credit_minor >= 0),
  check ((debit_minor > 0 and credit_minor = 0) or (credit_minor > 0 and debit_minor = 0))
);
create index if not exists ledger_entries_tx_idx on public.ledger_entries(transaction_id);

-- Create customer profile on Supabase Auth signup. Role is always customer by default.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles(id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name',''));
  return new;
end $$;

drop trigger if exists on_auth_user_created_takiyahub on auth.users;
create trigger on_auth_user_created_takiyahub
after insert on auth.users
for each row execute function public.handle_new_user();

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin' and p.is_active = true
  );
$$;

create or replace function public.apply_as_seller(
  p_legal_name text, p_shop_name text, p_description text, p_contact_phone text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  -- Serialize applications per account so concurrent requests cannot create duplicates.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(auth.uid()::text, 0)
  );
  if exists (
    select 1 from public.seller_applications
    where user_id=auth.uid() and status='pending'
  ) then
    raise exception 'A seller application is already pending review';
  end if;
  if length(trim(coalesce(p_legal_name,''))) < 3
     or length(trim(coalesce(p_shop_name,''))) < 2
     or length(trim(coalesce(p_description,''))) < 20
     or length(trim(coalesce(p_contact_phone,''))) < 7 then
    raise exception 'Please provide complete seller application details';
  end if;
  if exists(select 1 from public.profiles where id=auth.uid() and role='seller') then
    raise exception 'Seller account already approved';
  end if;
  insert into public.seller_applications(user_id,legal_name,shop_name,description,contact_phone)
  values(auth.uid(),trim(p_legal_name),trim(p_shop_name),trim(p_description),trim(p_contact_phone))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.review_seller_application(
  p_application_id uuid, p_approve boolean, p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_user_id uuid; v_user_active boolean;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_note is not null and length(trim(p_note)) > 500 then
    raise exception 'Review note must be 500 characters or fewer';
  end if;
  if not p_approve and length(trim(coalesce(p_note,''))) < 5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  select user_id into v_user_id from public.seller_applications
   where id=p_application_id and status='pending' for update;
  if v_user_id is null then raise exception 'Pending application not found'; end if;
  if p_approve then
    select is_active into v_user_active
    from public.profiles where id=v_user_id for update;
    if v_user_active is distinct from true then
      raise exception 'Only an active account can be approved as a seller';
    end if;
  end if;
  update public.seller_applications
    set status=case when p_approve then 'approved'::public.seller_application_status else 'rejected'::public.seller_application_status end,
        reviewer_id=auth.uid(), review_note=p_note, reviewed_at=now(), updated_at=now()
    where id=p_application_id;
  if p_approve then
    update public.profiles set role='seller', updated_at=now() where id=v_user_id;
  end if;
end $$;

-- Protect role changes: users may update only their public profile fields.
create or replace function public.guard_profile_update()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if new.role is distinct from old.role or new.is_active is distinct from old.is_active then
    if not public.is_admin() then raise exception 'Role and account status are admin controlled'; end if;
  end if;
  return new;
end $$;
drop trigger if exists guard_profile_update_takiyahub on public.profiles;
create trigger guard_profile_update_takiyahub before update on public.profiles
for each row execute function public.guard_profile_update();

-- RLS
alter table public.profiles enable row level security;
alter table public.seller_applications enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.ledger_accounts enable row level security;
alter table public.ledger_transactions enable row level security;
alter table public.ledger_entries enable row level security;

drop policy if exists profiles_select_self_or_admin on public.profiles;
create policy profiles_select_self_or_admin on public.profiles for select to authenticated
using (id=(select auth.uid()) or public.is_admin());
drop policy if exists profiles_update_self_or_admin on public.profiles;
create policy profiles_update_self_or_admin on public.profiles for update to authenticated
using (id=(select auth.uid()) or public.is_admin())
with check (id=(select auth.uid()) or public.is_admin());

drop policy if exists seller_apps_select_owner_admin on public.seller_applications;
create policy seller_apps_select_owner_admin on public.seller_applications for select to authenticated
using (user_id=(select auth.uid()) or public.is_admin());
-- Inserts happen only through apply_as_seller RPC.
drop policy if exists seller_apps_admin_update on public.seller_applications;
create policy seller_apps_admin_update on public.seller_applications for update to authenticated
using (public.is_admin()) with check (public.is_admin());

drop policy if exists products_public_read on public.products;
create policy products_public_read on public.products for select to anon, authenticated
using (
  (
    status='published'
    and exists (
      select 1 from public.profiles seller_profile
      where seller_profile.id=products.seller_id
        and seller_profile.role='seller'
        and seller_profile.is_active=true
    )
  )
  or seller_id=(select auth.uid())
  or public.is_admin()
);
drop policy if exists products_seller_insert on public.products;
create policy products_seller_insert on public.products for insert to authenticated
with check (seller_id=(select auth.uid()) and status in ('draft','pending_review') and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active));
drop policy if exists products_seller_update on public.products;
create policy products_seller_update on public.products for update to authenticated
using ((seller_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin())
with check ((seller_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin());

drop policy if exists orders_customer_read on public.orders;
create policy orders_customer_read on public.orders for select to authenticated
using (customer_id=(select auth.uid()) or public.is_admin());
drop policy if exists order_items_customer_seller_admin_read on public.order_items;
create policy order_items_customer_seller_admin_read on public.order_items for select to authenticated
using (
  public.is_admin()
  or seller_id=(select auth.uid())
  or exists(select 1 from public.orders o where o.id=order_id and o.customer_id=(select auth.uid()))
);
-- Order writes are intentionally unavailable until a trusted checkout/payment flow is implemented.

drop policy if exists ledger_admin_read on public.ledger_accounts;
create policy ledger_admin_read on public.ledger_accounts for select to authenticated using (public.is_admin());
drop policy if exists ledger_tx_admin_read on public.ledger_transactions;
create policy ledger_tx_admin_read on public.ledger_transactions for select to authenticated using (public.is_admin());
drop policy if exists ledger_entries_admin_read on public.ledger_entries;
create policy ledger_entries_admin_read on public.ledger_entries for select to authenticated using (public.is_admin());

-- No direct client writes to ledger tables. Server-side audited posting RPCs must be added
-- only after payment, refund and commission rules are agreed and tested.
revoke all on public.ledger_accounts, public.ledger_transactions, public.ledger_entries from anon, authenticated;
grant select on public.ledger_accounts, public.ledger_transactions, public.ledger_entries to authenticated;
grant select, update on public.profiles to authenticated;
grant select on public.seller_applications, public.products, public.orders, public.order_items to authenticated;
grant select on public.products to anon;
grant execute on function public.is_admin() to anon, authenticated;
grant execute on function public.apply_as_seller(text,text,text,text) to authenticated;
grant execute on function public.review_seller_application(uuid,boolean,text) to authenticated;

-- Seed standard ledger chart of accounts; no balances are created.
insert into public.ledger_accounts(code,name,account_type)
values
 ('1000','Payment Clearing','asset'),
 ('2000','Seller Payable','liability'),
 ('2100','Customer Refund Payable','liability'),
 ('4000','Marketplace Commission Revenue','income'),
 ('5000','Payment Processing Expense','expense')
on conflict(code) do nothing;

-- Verify balanced journal entries before commit (future server-side posting must use this rule).
create or replace function public.ledger_transaction_is_balanced(p_transaction_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
 select coalesce(sum(debit_minor),0)=coalesce(sum(credit_minor),0)
 from public.ledger_entries where transaction_id=p_transaction_id
$$;
revoke all on function public.ledger_transaction_is_balanced(uuid) from public, anon, authenticated;


-- Admin-only listing moderation. Sellers cannot publish their own listings.
create or replace function public.review_product_listing(
  p_product_id uuid, p_approve boolean, p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  perform 1 from public.products
   where id=p_product_id and status='pending_review' for update;
  if not found then raise exception 'Pending listing not found'; end if;
  update public.products
    set status=case when p_approve then 'published'::public.listing_status else 'rejected'::public.listing_status end,
        rejection_note=case when p_approve then null else p_note end,
        published_at=case when p_approve then now() else null end,
        updated_at=now()
    where id=p_product_id;
end $$;
revoke all on function public.review_product_listing(uuid,boolean,text) from public, anon;
grant execute on function public.review_product_listing(uuid,boolean,text) to authenticated;
