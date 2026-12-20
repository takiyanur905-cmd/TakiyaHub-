-- TakiyaHub core foundation: identity, feature registry, shared commerce and immutable ledger.
-- All monetary values are integer BDT paisa (BIGINT).
begin;

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_roles (
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('customer','seller','super_admin','finance_admin','content_admin','seller_admin','support_admin','analyst')),
  granted_by uuid references auth.users(id),
  granted_at timestamptz not null default now(),
  primary key (user_id, role)
);

create table if not exists public.feature_catalog (
  feature_key text primary key,
  serial_no smallint not null unique check (serial_no between 1 and 18),
  name text not null,
  enabled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.feature_catalog(feature_key, serial_no, name) values
 ('advertising',1,'Advertising Revenue'),
 ('digital_products',2,'Digital Products Marketplace'),
 ('affiliate',3,'Affiliate Marketing'),
 ('sponsored_promotion',4,'Sponsored Promotion'),
 ('services',5,'Service Marketplace'),
 ('classifieds',6,'Classifieds'),
 ('business_directory',7,'Business Directory'),
 ('jobs',8,'Job Marketplace'),
 ('courses',9,'Online Courses'),
 ('premium_membership',10,'Premium Membership'),
 ('saas_tools',11,'SaaS Tools'),
 ('event_tickets',12,'Event Tickets'),
 ('appointments',13,'Appointment Booking'),
 ('physical_products',14,'Physical Products Marketplace'),
 ('hosting_reseller',15,'Hosting & Domain Reseller'),
 ('print_on_demand',16,'Print-on-Demand'),
 ('lead_generation',17,'Lead Generation'),
 ('paid_newsletter',18,'Paid Newsletter')
on conflict (feature_key) do update
set serial_no = excluded.serial_no, name = excluded.name;

create table if not exists public.seller_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  business_name text not null,
  verification_status text not null default 'pending'
    check (verification_status in ('pending','approved','rejected','suspended')),
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number text not null unique,
  customer_id uuid not null references auth.users(id),
  seller_id uuid references auth.users(id),
  feature_key text not null references public.feature_catalog(feature_key),
  status text not null default 'pending'
    check (status in ('pending','awaiting_payment','paid','processing','fulfilled','cancelled','refunded','partially_refunded')),
  currency char(3) not null default 'BDT' check (currency = 'BDT'),
  subtotal_paisa bigint not null check (subtotal_paisa >= 0),
  commission_paisa bigint not null default 0 check (commission_paisa >= 0),
  total_paisa bigint not null check (total_paisa >= 0),
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (total_paisa = subtotal_paisa)
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  provider text not null,
  provider_reference text,
  idempotency_key text not null unique,
  amount_paisa bigint not null check (amount_paisa > 0),
  status text not null default 'pending'
    check (status in ('pending','submitted','approved','rejected','failed','refunded')),
  evidence_uri text,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique(provider, provider_reference)
);

create table if not exists public.commissions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  seller_id uuid not null references auth.users(id),
  amount_paisa bigint not null check (amount_paisa >= 0),
  rate_bps integer check (rate_bps between 0 and 10000),
  status text not null default 'pending'
    check (status in ('pending','approved','reversed','paid')),
  created_at timestamptz not null default now(),
  unique(order_id, seller_id)
);

create table if not exists public.refunds (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.payments(id),
  idempotency_key text not null unique,
  amount_paisa bigint not null check (amount_paisa > 0),
  reason text not null,
  status text not null default 'requested'
    check (status in ('requested','approved','rejected','processing','completed','failed')),
  requested_by uuid not null references auth.users(id),
  approved_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check (approved_by is null or approved_by <> requested_by)
);

create table if not exists public.payouts (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references auth.users(id),
  idempotency_key text not null unique,
  amount_paisa bigint not null check (amount_paisa > 0),
  method text not null,
  destination_masked text not null,
  status text not null default 'requested'
    check (status in ('requested','under_review','approved','processing','paid','rejected','failed')),
  proof_uri text,
  requested_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  paid_at timestamptz,
  check (status <> 'paid' or (proof_uri is not null and paid_at is not null)),
  check (reviewed_by is null or reviewed_by <> seller_id)
);

create table if not exists public.ledger_accounts (
  id uuid primary key default gen_random_uuid(),
  account_code text not null unique,
  account_name text not null,
  account_type text not null check (account_type in ('asset','liability','equity','revenue','expense')),
  owner_user_id uuid references auth.users(id),
  currency char(3) not null default 'BDT' check (currency = 'BDT'),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  idempotency_key text not null unique,
  source_type text not null,
  source_id uuid,
  description text not null,
  posted_by uuid references auth.users(id),
  posted_at timestamptz not null default now()
);

create table if not exists public.journal_lines (
  id bigint generated always as identity primary key,
  journal_entry_id uuid not null references public.journal_entries(id),
  account_id uuid not null references public.ledger_accounts(id),
  debit_paisa bigint not null default 0 check (debit_paisa >= 0),
  credit_paisa bigint not null default 0 check (credit_paisa >= 0),
  created_at timestamptz not null default now(),
  check ((debit_paisa > 0 and credit_paisa = 0) or (credit_paisa > 0 and debit_paisa = 0))
);

create index if not exists orders_customer_created_idx on public.orders(customer_id, created_at desc);
create index if not exists orders_seller_created_idx on public.orders(seller_id, created_at desc);
create index if not exists payments_order_idx on public.payments(order_id);
create index if not exists commissions_seller_status_idx on public.commissions(seller_id, status);
create index if not exists payouts_seller_status_idx on public.payouts(seller_id, status);
create index if not exists journal_lines_account_idx on public.journal_lines(account_id);

create or replace function public.prevent_ledger_mutation()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  raise exception 'Ledger records are immutable; post a correcting journal entry instead';
end;
$$;

drop trigger if exists journal_entries_immutable on public.journal_entries;
create trigger journal_entries_immutable
before update or delete on public.journal_entries
for each row execute function public.prevent_ledger_mutation();

drop trigger if exists journal_lines_immutable on public.journal_lines;
create trigger journal_lines_immutable
before update or delete on public.journal_lines
for each row execute function public.prevent_ledger_mutation();

create or replace function public.post_journal_entry(
  p_idempotency_key text,
  p_source_type text,
  p_source_id uuid,
  p_description text,
  p_lines jsonb
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_entry_id uuid;
  v_debits numeric;
  v_credits numeric;
  v_count integer;
begin
  if p_idempotency_key is null or length(trim(p_idempotency_key)) = 0 then
    raise exception 'idempotency key is required';
  end if;
  if jsonb_typeof(p_lines) <> 'array' then
    raise exception 'journal lines must be a JSON array';
  end if;

  select count(*),
         coalesce(sum((x->>'debit_paisa')::numeric),0),
         coalesce(sum((x->>'credit_paisa')::numeric),0)
    into v_count, v_debits, v_credits
  from jsonb_array_elements(p_lines) x;

  if v_count < 2 or v_debits <= 0 or v_debits <> v_credits then
    raise exception 'journal entry must contain at least two lines and balanced positive totals';
  end if;

  insert into public.journal_entries(idempotency_key, source_type, source_id, description, posted_by)
  values (p_idempotency_key, p_source_type, p_source_id, p_description, auth.uid())
  on conflict (idempotency_key) do nothing
  returning id into v_entry_id;

  if v_entry_id is null then
    select id into v_entry_id from public.journal_entries where idempotency_key = p_idempotency_key;
    return v_entry_id;
  end if;

  insert into public.journal_lines(journal_entry_id, account_id, debit_paisa, credit_paisa)
  select v_entry_id,
         (x->>'account_id')::uuid,
         coalesce((x->>'debit_paisa')::bigint,0),
         coalesce((x->>'credit_paisa')::bigint,0)
  from jsonb_array_elements(p_lines) x;

  if exists (
    select 1 from public.journal_lines jl
    join public.ledger_accounts la on la.id = jl.account_id
    where jl.journal_entry_id = v_entry_id and not la.is_active
  ) then
    raise exception 'inactive ledger account';
  end if;

  return v_entry_id;
exception when unique_violation then
  select id into v_entry_id from public.journal_entries where idempotency_key = p_idempotency_key;
  return v_entry_id;
end;
$$;

revoke all on function public.post_journal_entry(text,text,uuid,text,jsonb) from public, anon, authenticated;
grant execute on function public.post_journal_entry(text,text,uuid,text,jsonb) to service_role;

alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;
alter table public.feature_catalog enable row level security;
alter table public.seller_profiles enable row level security;
alter table public.orders enable row level security;
alter table public.payments enable row level security;
alter table public.commissions enable row level security;
alter table public.refunds enable row level security;
alter table public.payouts enable row level security;
alter table public.ledger_accounts enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;

drop policy if exists profiles_select_self on public.profiles;
create policy profiles_select_self on public.profiles for select to authenticated using (id = auth.uid());
drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists feature_catalog_read_enabled on public.feature_catalog;
create policy feature_catalog_read_enabled on public.feature_catalog for select to anon, authenticated using (enabled = true);

drop policy if exists seller_profile_read_self on public.seller_profiles;
create policy seller_profile_read_self on public.seller_profiles for select to authenticated using (user_id = auth.uid());

drop policy if exists orders_read_participant on public.orders;
create policy orders_read_participant on public.orders for select to authenticated using (customer_id = auth.uid() or seller_id = auth.uid());

drop policy if exists payments_read_customer on public.payments;
create policy payments_read_customer on public.payments for select to authenticated using (
  exists (select 1 from public.orders o where o.id = order_id and o.customer_id = auth.uid())
);

drop policy if exists commissions_read_seller on public.commissions;
create policy commissions_read_seller on public.commissions for select to authenticated using (seller_id = auth.uid());

drop policy if exists refunds_read_requester on public.refunds;
create policy refunds_read_requester on public.refunds for select to authenticated using (requested_by = auth.uid());

drop policy if exists payouts_read_seller on public.payouts;
create policy payouts_read_seller on public.payouts for select to authenticated using (seller_id = auth.uid());

-- No browser-client write policies are intentionally created for financial or ledger tables.
commit;
