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
grant all on public.refund_reviews to anon, authenticated;
alter table public.refunds enable row level security;
alter table public.refund_reviews enable row level security;
create policy refunds_read_requester on public.refunds for select to authenticated
  using (requested_by=auth.uid() or public.is_finance_admin());
create policy refund_reviews_finance_read on public.refund_reviews for select to authenticated
  using (public.is_finance_admin());
grant all on public.refunds to anon, authenticated;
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
create table public.affiliate_clicks(id uuid primary key);
create table public.affiliate_programs(id uuid primary key);
create table public.affiliate_commissions(
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) unique,
  click_id uuid not null references public.affiliate_clicks(id),
  program_id uuid not null references public.affiliate_programs(id),
  referrer_user_id uuid not null references auth.users(id),
  amount_paisa bigint not null check(amount_paisa>=0),
  rate_bps integer not null check(rate_bps between 0 and 10000),
  status text not null default 'approved' check(status in ('approved','reversed')),
  created_at timestamptz not null default now()
);
create table public.affiliate_commission_adjustments(
  id uuid primary key default gen_random_uuid(),
  commission_id uuid not null references public.affiliate_commissions(id),
  refund_id uuid not null references public.refunds(id),
  amount_paisa bigint not null check(amount_paisa>0),
  reason text not null,
  created_at timestamptz not null default now(),
  unique(commission_id,refund_id)
);

create or replace function public.adjust_affiliate_commission_after_refund()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_payment public.payments%rowtype;
  v_commission public.affiliate_commissions%rowtype;
  v_adjustment bigint;
  v_prior_adjustment bigint;
  v_completed_refunds bigint;
  v_target_adjustment bigint;
begin
  if old.status is distinct from new.status and new.status='completed' then
    select * into v_payment from public.payments where id=new.payment_id;
    if found and v_payment.amount_paisa>0 then
      select * into v_commission
        from public.affiliate_commissions
       where order_id=v_payment.order_id
       for update;
      if found then
        select coalesce(sum(amount_paisa),0)
          into v_prior_adjustment
          from public.affiliate_commission_adjustments
         where commission_id=v_commission.id;
        select coalesce(sum(amount_paisa),0)
          into v_completed_refunds
          from public.refunds
         where payment_id=v_payment.id and status='completed';
        v_target_adjustment:=floor(
          (v_commission.amount_paisa::numeric
           * least(v_completed_refunds,v_payment.amount_paisa))
          / v_payment.amount_paisa
        )::bigint;
        v_adjustment:=greatest(
          least(v_target_adjustment,v_commission.amount_paisa)-v_prior_adjustment,0
        );
        if v_adjustment>0 then
          insert into public.affiliate_commission_adjustments(
            commission_id,refund_id,amount_paisa,reason
          )
          values(
            v_commission.id,new.id,v_adjustment,
            'Pro-rata adjustment for completed customer refund'
          )
          on conflict(commission_id,refund_id) do nothing;
          if (select coalesce(sum(amount_paisa),0)
                from public.affiliate_commission_adjustments
               where commission_id=v_commission.id)>=v_commission.amount_paisa then
            update public.affiliate_commissions
               set status='reversed'
             where id=v_commission.id;
          end if;
        end if;
      end if;
    end if;
  end if;
  return new;
end
$function$;

create trigger refunds_adjust_affiliate_commission
after update of status on public.refunds
for each row execute function public.adjust_affiliate_commission_after_refund();

grant all on public.affiliate_commissions, public.affiliate_commission_adjustments to anon, authenticated;
alter table public.affiliate_commissions enable row level security;
alter table public.affiliate_commission_adjustments enable row level security;
create policy affiliate_commissions_read_owner on public.affiliate_commissions
  for select to authenticated
  using (referrer_user_id=auth.uid() or public.is_finance_admin());
create policy affiliate_adjustments_read_owner on public.affiliate_commission_adjustments
  for select to authenticated
  using (
    exists (
      select 1 from public.affiliate_commissions c
       where c.id=commission_id
         and (c.referrer_user_id=auth.uid() or public.is_finance_admin())
    )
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

do $$
begin
  if not exists (select 1 from pg_roles where rolname='supabase_admin') then
    create role supabase_admin;
  end if;
end $$;
grant usage, create on schema public to supabase_admin;
alter default privileges for role supabase_admin in schema public
  grant all on tables to anon, authenticated;

grant truncate on all tables in schema public to anon, authenticated;
