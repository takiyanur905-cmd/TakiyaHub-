-- Disposable fixture for the Staging-specific payout maker-checker draft.
create schema auth;
create role authenticated nologin;
create role anon nologin;
create role service_role nologin;
create table auth.users(id uuid primary key);
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;

create table public.user_roles(
  user_id uuid not null references auth.users(id),
  role text not null,
  primary key(user_id,role)
);
create or replace function public.is_finance_admin()
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.user_roles where user_id=auth.uid() and role in ('super_admin','finance_admin')) $$;

create table public.seller_profiles(
  user_id uuid primary key references auth.users(id),
  verification_status text not null
);
create table public.payouts(
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references auth.users(id),
  idempotency_key text not null unique,
  amount_paisa bigint not null check(amount_paisa>0),
  method text not null,
  destination_masked text not null,
  status text not null default 'requested'
    check(status in ('requested','under_review','approved','processing','paid','rejected','failed')),
  proof_uri text,
  requested_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  paid_at timestamptz
);
create table public.orders(
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id),
  seller_id uuid references auth.users(id)
);
create table public.payments(
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  amount_paisa bigint not null
);
create table public.refunds(
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.payments(id),
  idempotency_key text not null unique,
  amount_paisa bigint not null,
  reason text not null,
  status text not null default 'requested',
  requested_by uuid not null references auth.users(id),
  approved_by uuid references auth.users(id)
);
create table public.refund_reviews(
  id uuid primary key default gen_random_uuid(),
  refund_id uuid not null references public.refunds(id),
  decision text not null,
  reviewer_id uuid not null references auth.users(id),
  reason text not null,
  unique(refund_id,decision)
);
grant select on public.refunds to authenticated;
create table public.commissions(
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  seller_id uuid not null references auth.users(id),
  amount_paisa bigint not null,
  status text not null
);
create table public.commission_adjustments(
  id uuid primary key default gen_random_uuid(),
  commission_id uuid not null references public.commissions(id),
  refund_id uuid not null references public.refunds(id),
  amount_paisa bigint not null,
  reason text not null,
  unique(commission_id,refund_id)
);
create table public.audit_logs(
  id uuid primary key default gen_random_uuid(),
  actor_id uuid,
  action text,
  entity_type text,
  entity_id uuid,
  after_data jsonb
);
grant select on public.payouts to authenticated;
create table public.payout_reviews(
  id uuid primary key default gen_random_uuid(),
  payout_id uuid not null references public.payouts(id),
  decision text not null check(decision in ('approved','rejected','paid')),
  reviewer_id uuid not null references auth.users(id),
  reason text not null,
  proof_uri text,
  created_at timestamptz not null default now(),
  unique(payout_id,decision)
);
create table public.ledger_accounts(
  id uuid primary key default gen_random_uuid(),
  account_code text not null unique,
  account_name text not null,
  account_type text not null,
  owner_user_id uuid references auth.users(id),
  currency char(3) not null default 'BDT',
  is_active boolean not null default true
);
create table public.journal_entries(
  id uuid primary key default gen_random_uuid(),
  idempotency_key text not null unique,
  source_type text not null,
  source_id uuid,
  description text not null,
  posted_by uuid references auth.users(id),
  posted_at timestamptz not null default now()
);
create table public.journal_lines(
  id bigint generated always as identity primary key,
  journal_entry_id uuid not null references public.journal_entries(id),
  account_id uuid not null references public.ledger_accounts(id),
  debit_paisa bigint not null default 0,
  credit_paisa bigint not null default 0,
  check((debit_paisa>0 and credit_paisa=0) or (credit_paisa>0 and debit_paisa=0))
);
create or replace function public.post_journal_entry(
  p_idempotency_key text,p_source_type text,p_source_id uuid,
  p_description text,p_lines jsonb
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_debit numeric; v_credit numeric; v_count int;
begin
  select id into v_id from public.journal_entries where idempotency_key=p_idempotency_key;
  if v_id is not null then return v_id; end if;
  select count(*),sum((x->>'debit_paisa')::numeric),sum((x->>'credit_paisa')::numeric)
    into v_count,v_debit,v_credit from jsonb_array_elements(p_lines) x;
  if v_count<2 or v_debit<=0 or v_debit<>v_credit then raise exception 'unbalanced journal'; end if;
  insert into public.journal_entries(idempotency_key,source_type,source_id,description,posted_by)
    values(p_idempotency_key,p_source_type,p_source_id,p_description,auth.uid()) returning id into v_id;
  insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
    select v_id,(x->>'account_id')::uuid,(x->>'debit_paisa')::bigint,(x->>'credit_paisa')::bigint
    from jsonb_array_elements(p_lines) x;
  return v_id;
end $$;
revoke all on function public.post_journal_entry(text,text,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.post_journal_entry(text,text,uuid,text,jsonb) to service_role;

insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000000001'),
 ('00000000-0000-0000-0000-000000000002'),
 ('00000000-0000-0000-0000-000000000003'),
 ('00000000-0000-0000-0000-000000000004');
insert into public.user_roles(user_id,role) values
 ('00000000-0000-0000-0000-000000000002','finance_admin'),
 ('00000000-0000-0000-0000-000000000003','finance_admin'),
 ('00000000-0000-0000-0000-000000000004','finance_admin');
insert into public.ledger_accounts(account_code,account_name,account_type,owner_user_id)
values
 ('seller_payable_00000000000000000000000000000001','Seller payable','liability','00000000-0000-0000-0000-000000000001'),
 ('cash_clearing','Provider clearing','asset',null),
 ('refunds_payable','Refunds payable','liability',null),
 ('seller_commission_reversal','Seller commission reversal','expense',null);

-- Seed the seller's already-earned NET payable so the payout settlement test
-- verifies a real funded liability, not merely a status transition.
insert into public.journal_entries(idempotency_key,source_type,description)
values('fixture-seller-net-earning-5000','seller_earning','Fixture seller NET earnings');
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,0,5000
  from public.journal_entries e
  cross join public.ledger_accounts a
 where e.idempotency_key='fixture-seller-net-earning-5000'
   and a.account_code='seller_payable_00000000000000000000000000000001';
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,5000,0
  from public.journal_entries e
  cross join public.ledger_accounts a
 where e.idempotency_key='fixture-seller-net-earning-5000'
   and a.account_code='cash_clearing';


-- Match the production helper contract in the isolated refund fixture.
create or replace function public.ensure_seller_payable_account(p_seller_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_code text;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_seller_id is null then raise exception 'seller id is required'; end if;
  v_code := 'seller_payable_' || replace(p_seller_id::text,'-','');
  insert into public.ledger_accounts(account_code,account_name,account_type,owner_user_id,currency,is_active)
  values(v_code,'Seller Payable - '||p_seller_id::text,'liability',p_seller_id,'BDT',true)
  on conflict(account_code) do update set is_active=true
   where public.ledger_accounts.account_type='liability'
     and public.ledger_accounts.owner_user_id=p_seller_id
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.ledger_accounts
     where account_code=v_code and account_type='liability'
       and owner_user_id=p_seller_id and currency='BDT' and is_active for update;
  end if;
  if v_id is null then raise exception 'incompatible seller payable account'; end if;
  return v_id;
end $$;
revoke all on function public.ensure_seller_payable_account(uuid) from public,anon,authenticated;
grant execute on function public.ensure_seller_payable_account(uuid) to authenticated;
