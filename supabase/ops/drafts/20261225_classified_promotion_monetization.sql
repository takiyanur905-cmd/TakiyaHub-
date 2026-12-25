-- Draft-only classified listing monetization: paid featured/urgent placement.
-- Base listings remain moderated and free. No payment provider or money movement is enabled here.
begin;

create table if not exists public.classified_promotion_plans (
  code text primary key check (code in ('featured_7d','urgent_7d')),
  label text not null check (length(trim(label)) between 3 and 100),
  duration_days integer not null check (duration_days between 1 and 30),
  amount_minor bigint not null default 0 check (amount_minor between 0 and 9000000000000000),
  currency text not null default 'BDT' check (currency='BDT'),
  is_active boolean not null default false,
  created_by uuid references public.profiles(id) on delete set null,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (not is_active or amount_minor > 0)
);

insert into public.classified_promotion_plans(code,label,duration_days,amount_minor,currency,is_active)
values
 ('featured_7d','Featured listing · 7 days',7,0,'BDT',false),
 ('urgent_7d','Urgent badge · 7 days',7,0,'BDT',false)
on conflict(code) do nothing;

create table if not exists public.classified_promotion_orders (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.classified_listings(id) on delete restrict,
  purchaser_id uuid references public.profiles(id) on delete set null,
  plan_code text not null references public.classified_promotion_plans(code) on update restrict on delete restrict,
  plan_label_snapshot text not null,
  duration_days integer not null check (duration_days between 1 and 30),
  amount_minor bigint not null check (amount_minor between 1 and 9000000000000000),
  currency text not null check (currency='BDT'),
  status text not null default 'pending_payment'
    check (status in ('pending_payment','active','expired','cancelled','refunded')),
  provider text,
  provider_reference text,
  idempotency_key uuid not null,
  paid_at timestamptz,
  starts_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(purchaser_id,idempotency_key),
  unique(provider,provider_reference),
  check ((provider is null) = (provider_reference is null)),
  check (
    (status='pending_payment' and provider is null and paid_at is null and starts_at is null and expires_at is null)
    or
    (status in ('active','expired','refunded') and provider is not null and paid_at is not null and starts_at is not null and expires_at is not null)
    or status='cancelled'
  )
);

create unique index if not exists classified_promotion_one_pending_per_listing_plan_idx
  on public.classified_promotion_orders(purchaser_id,listing_id,plan_code)
  where status='pending_payment';
create index if not exists classified_promotion_public_active_idx
  on public.classified_promotion_orders(status,expires_at,listing_id);
create index if not exists classified_promotion_owner_history_idx
  on public.classified_promotion_orders(purchaser_id,created_at desc);

alter table public.classified_promotion_plans enable row level security;
alter table public.classified_promotion_orders enable row level security;

revoke all on public.classified_promotion_plans from public,anon,authenticated;
revoke all on public.classified_promotion_orders from public,anon,authenticated;
grant select(code,label,duration_days,amount_minor,currency,is_active,updated_at)
  on public.classified_promotion_plans to anon,authenticated;
grant select(listing_id,plan_code,plan_label_snapshot,starts_at,expires_at,status)
  on public.classified_promotion_orders to anon;
grant select(id,listing_id,plan_code,plan_label_snapshot,duration_days,amount_minor,currency,status,created_at,paid_at,starts_at,expires_at)
  on public.classified_promotion_orders to authenticated;

drop policy if exists classified_promotion_plans_public_active_read on public.classified_promotion_plans;
create policy classified_promotion_plans_public_active_read on public.classified_promotion_plans
for select to anon using (is_active=true);
drop policy if exists classified_promotion_plans_authenticated_read on public.classified_promotion_plans;
create policy classified_promotion_plans_authenticated_read on public.classified_promotion_plans
for select to authenticated using (is_active=true or public.is_admin());

drop policy if exists classified_promotion_orders_public_active_read on public.classified_promotion_orders;
create policy classified_promotion_orders_public_active_read on public.classified_promotion_orders
for select to anon using (status='active' and starts_at<=now() and expires_at>now());
drop policy if exists classified_promotion_orders_authenticated_read on public.classified_promotion_orders;
create policy classified_promotion_orders_authenticated_read on public.classified_promotion_orders
for select to authenticated using (
  purchaser_id=(select auth.uid()) or public.is_admin()
  or (status='active' and starts_at<=now() and expires_at>now())
);

create or replace view public.classified_active_promotions
with (security_invoker=true) as
select listing_id,plan_code,plan_label_snapshot,starts_at,expires_at
from public.classified_promotion_orders
where status='active' and starts_at<=now() and expires_at>now();
grant select on public.classified_active_promotions to anon,authenticated;

create or replace function public.manage_classified_promotion_plan(
  p_code text,
  p_label text,
  p_duration_days integer,
  p_amount_minor bigint,
  p_is_active boolean
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_code is null or p_code not in ('featured_7d','urgent_7d') then raise exception 'Unsupported classified promotion plan'; end if;
  if length(trim(coalesce(p_label,''))) not between 3 and 100 then raise exception 'Plan label must be 3–100 characters'; end if;
  if p_duration_days is null or p_duration_days not between 1 and 30 then raise exception 'Plan duration must be 1–30 days'; end if;
  if p_amount_minor is null or p_amount_minor not between 0 and 9000000000000000 then raise exception 'Invalid BDT plan price'; end if;
  if p_is_active is null or (p_is_active and p_amount_minor=0) then raise exception 'An active plan requires an explicit positive price'; end if;
  insert into public.classified_promotion_plans(code,label,duration_days,amount_minor,currency,is_active,created_by,updated_by)
  values(p_code,trim(p_label),p_duration_days,p_amount_minor,'BDT',p_is_active,auth.uid(),auth.uid())
  on conflict(code) do update set
    label=excluded.label,
    duration_days=excluded.duration_days,
    amount_minor=excluded.amount_minor,
    currency='BDT',
    is_active=excluded.is_active,
    updated_by=auth.uid(),
    updated_at=now();
end $$;
revoke all on function public.manage_classified_promotion_plan(text,text,integer,bigint,boolean) from public,anon,service_role;
grant execute on function public.manage_classified_promotion_plan(text,text,integer,bigint,boolean) to authenticated;

create or replace function public.create_classified_promotion_order(
  p_listing_id uuid,
  p_plan_code text,
  p_idempotency_key uuid
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_listing public.classified_listings%rowtype;
  v_plan public.classified_promotion_plans%rowtype;
  v_existing public.classified_promotion_orders%rowtype;
  v_order_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key is required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  select * into v_listing from public.classified_listings where id=p_listing_id for update;
  if not found or v_listing.owner_id is distinct from auth.uid() or v_listing.status<>'published' then
    raise exception 'Only the owner of a published classified listing can request promotion';
  end if;
  select * into v_plan from public.classified_promotion_plans where code=p_plan_code and is_active=true;
  if not found or v_plan.amount_minor<=0 then raise exception 'Classified promotion plan is not available'; end if;

  select * into v_existing from public.classified_promotion_orders
  where purchaser_id=auth.uid()
    and (idempotency_key=p_idempotency_key or
      (listing_id=p_listing_id and plan_code=p_plan_code and status='pending_payment'))
  order by created_at desc limit 1 for update;
  if found then
    if v_existing.listing_id<>p_listing_id or v_existing.plan_code<>p_plan_code then
      raise exception 'Idempotency key was already used for a different promotion';
    end if;
    return v_existing.id;
  end if;

  insert into public.classified_promotion_orders(
    listing_id,purchaser_id,plan_code,plan_label_snapshot,duration_days,
    amount_minor,currency,status,idempotency_key
  ) values (
    p_listing_id,auth.uid(),v_plan.code,v_plan.label,v_plan.duration_days,
    v_plan.amount_minor,'BDT','pending_payment',p_idempotency_key
  ) on conflict do nothing returning id into v_order_id;
  if v_order_id is null then
    select * into v_existing from public.classified_promotion_orders
    where purchaser_id=auth.uid()
      and (idempotency_key=p_idempotency_key or
        (listing_id=p_listing_id and plan_code=p_plan_code and status='pending_payment'))
    order by created_at desc limit 1 for update;
    if not found or v_existing.listing_id<>p_listing_id or v_existing.plan_code<>p_plan_code then
      raise exception 'Conflicting promotion order already exists';
    end if;
    return v_existing.id;
  end if;
  return v_order_id;
end $$;
revoke all on function public.create_classified_promotion_order(uuid,text,uuid) from public,anon,service_role;
grant execute on function public.create_classified_promotion_order(uuid,text,uuid) to authenticated;

create or replace function public.record_classified_promotion_payment(
  p_order_id uuid,
  p_provider text,
  p_provider_reference text,
  p_amount_minor bigint,
  p_currency text
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_order public.classified_promotion_orders%rowtype;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Service role required'; end if;
  if p_provider is null or p_provider !~ '^[a-zA-Z0-9._-]{2,80}$'
     or p_provider_reference is null or length(trim(p_provider_reference)) not between 5 and 200 then
    raise exception 'Valid provider and provider reference are required';
  end if;
  select * into v_order from public.classified_promotion_orders where id=p_order_id for update;
  if not found then raise exception 'Promotion order not found'; end if;
  if v_order.status='active' then
    if v_order.provider=p_provider and v_order.provider_reference=p_provider_reference
       and v_order.amount_minor=p_amount_minor and v_order.currency=p_currency then return; end if;
    raise exception 'Promotion payment already recorded with different evidence';
  end if;
  if v_order.status<>'pending_payment' then raise exception 'Promotion order is not payable'; end if;
  if p_amount_minor is distinct from v_order.amount_minor or p_currency is distinct from v_order.currency then
    raise exception 'Verified payment amount or currency does not match the order';
  end if;
  update public.classified_promotion_orders set
    status='active',
    provider=trim(p_provider),
    provider_reference=trim(p_provider_reference),
    paid_at=now(),
    starts_at=now(),
    expires_at=now()+(v_order.duration_days * interval '1 day'),
    updated_at=now()
  where id=p_order_id;
end $$;
revoke all on function public.record_classified_promotion_payment(uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.record_classified_promotion_payment(uuid,text,text,bigint,text) to service_role;

drop trigger if exists classified_promotion_plans_updated_at on public.classified_promotion_plans;
create trigger classified_promotion_plans_updated_at before update on public.classified_promotion_plans
for each row execute function public.set_updated_at();
drop trigger if exists classified_promotion_orders_updated_at on public.classified_promotion_orders;
create trigger classified_promotion_orders_updated_at before update on public.classified_promotion_orders
for each row execute function public.set_updated_at();

commit;
