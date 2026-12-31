-- Draft-only Affiliate attribution and commission estimate.
-- No commission is captured, posted to a ledger, or paid from this feature.
begin;

create table if not exists public.affiliate_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles(id) on delete restrict,
  affiliate_code text not null unique check (affiliate_code ~ '^[A-F0-9]{12}$'),
  status text not null default 'pending' check (status in ('pending','approved','rejected','suspended')),
  commission_bps integer not null default 0 check (commission_bps between 0 and 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status='approved' or commission_bps=0)
);

create table if not exists public.affiliate_attributions (
  id uuid primary key default gen_random_uuid(),
  referred_customer_id uuid not null unique references public.profiles(id) on delete restrict,
  affiliate_account_id uuid not null references public.affiliate_accounts(id) on delete restrict,
  attributed_at timestamptz not null default now()
);
create index if not exists affiliate_attributions_account_idx
  on public.affiliate_attributions(affiliate_account_id,attributed_at desc);

alter table public.affiliate_accounts enable row level security;
alter table public.affiliate_attributions enable row level security;
revoke all on public.affiliate_accounts,public.affiliate_attributions from public,anon,authenticated;
grant select on public.affiliate_accounts,public.affiliate_attributions to authenticated;

drop policy if exists affiliate_accounts_owner_admin_read on public.affiliate_accounts;
create policy affiliate_accounts_owner_admin_read on public.affiliate_accounts
for select to authenticated using (user_id=auth.uid() or public.is_admin());
drop policy if exists affiliate_attributions_admin_read on public.affiliate_attributions;
create policy affiliate_attributions_admin_read on public.affiliate_attributions
for select to authenticated using (public.is_admin());

create or replace function public.apply_for_affiliate()
returns text
language plpgsql security definer set search_path = ''
as $$
declare v_code text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='customer' and p.is_active=true) then
    raise exception 'An active customer account is required';
  end if;
  if exists(select 1 from public.affiliate_accounts where user_id=auth.uid()) then
    raise exception 'Affiliate application already exists';
  end if;
  v_code:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
  insert into public.affiliate_accounts(user_id,affiliate_code,status,commission_bps)
  values(auth.uid(),v_code,'pending',0);
  return v_code;
end $$;
revoke all on function public.apply_for_affiliate() from public,anon,service_role;
grant execute on function public.apply_for_affiliate() to authenticated;

create or replace function public.manage_affiliate_account(
  p_affiliate_user_id uuid,
  p_status text,
  p_commission_bps integer default 0
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_status is null or p_status not in ('pending','approved','rejected','suspended') then
    raise exception 'Invalid affiliate status';
  end if;
  if p_commission_bps is null or p_commission_bps not between 0 and 2000 then
    raise exception 'Affiliate rate must be 0–2000 basis points';
  end if;
  if p_status<>'approved' and p_commission_bps<>0 then
    raise exception 'Only approved affiliates may have a commission rate';
  end if;
  update public.affiliate_accounts
     set status=p_status,commission_bps=p_commission_bps,updated_at=now()
   where user_id=p_affiliate_user_id;
  if not found then raise exception 'Affiliate application not found'; end if;
end $$;
revoke all on function public.manage_affiliate_account(uuid,text,integer) from public,anon,service_role;
grant execute on function public.manage_affiliate_account(uuid,text,integer) to authenticated;

create or replace function public.attribute_affiliate_referral(p_affiliate_code text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare v_affiliate public.affiliate_accounts%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='customer' and p.is_active=true) then
    raise exception 'An active customer account is required';
  end if;
  if exists(select 1 from public.orders o where o.customer_id=auth.uid()) then
    raise exception 'Referral attribution must happen before the first order';
  end if;
  if exists(select 1 from public.affiliate_attributions where referred_customer_id=auth.uid()) then
    raise exception 'A referral is already attributed to this account';
  end if;
  select * into v_affiliate from public.affiliate_accounts
   where affiliate_code=upper(trim(coalesce(p_affiliate_code,''))) and status='approved';
  if not found then raise exception 'Approved affiliate code not found'; end if;
  if v_affiliate.user_id=auth.uid() then raise exception 'Self-referral is not allowed'; end if;
  insert into public.affiliate_attributions(referred_customer_id,affiliate_account_id)
  values(auth.uid(),v_affiliate.id);
end $$;
revoke all on function public.attribute_affiliate_referral(text) from public,anon,service_role;
grant execute on function public.attribute_affiliate_referral(text) to authenticated;

create or replace function public.get_affiliate_commission_preview(p_order_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_affiliate public.affiliate_accounts%rowtype;
  v_fee bigint:=0;
  v_attributed boolean:=false;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_order from public.orders where id=p_order_id;
  if not found then raise exception 'Order not found'; end if;
  if v_order.customer_id<>auth.uid() and not public.is_admin() then
    raise exception 'Order access denied';
  end if;
  if v_order.status<>'pending_payment' then
    raise exception 'Affiliate estimate is available only for unpaid order drafts';
  end if;
  select aa.* into v_affiliate
    from public.affiliate_attributions at
    join public.affiliate_accounts aa on aa.id=at.affiliate_account_id
    join public.profiles ap on ap.id=aa.user_id
   where at.referred_customer_id=v_order.customer_id
     and aa.status='approved' and ap.role='customer' and ap.is_active=true;
  if found then
    v_attributed:=true;
    v_fee:=floor(v_order.subtotal_minor::numeric*v_affiliate.commission_bps/10000)::bigint;
  end if;
  return jsonb_build_object(
    'order_id',p_order_id,
    'attributed',v_attributed,
    'commission_bps',case when v_attributed then v_affiliate.commission_bps else 0 end,
    'estimated_commission_minor',v_fee,
    'currency',v_order.currency,
    'preview_only',true,
    'collection_enabled',false,
    'payout_enabled',false
  );
end $$;
revoke all on function public.get_affiliate_commission_preview(uuid) from public,anon,service_role;
grant execute on function public.get_affiliate_commission_preview(uuid) to authenticated;

commit;
