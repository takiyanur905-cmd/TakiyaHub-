-- TakiyaHub seller payout request and audited settlement ledger.
-- This records a payout only AFTER an administrator has independently confirmed
-- the external transfer. It does not initiate bank/MFS transfers or call a payment API.
create table if not exists public.seller_payout_requests (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.profiles(id) on delete restrict,
  amount_minor bigint not null check (amount_minor > 0),
  currency char(3) not null default 'BDT' check (currency='BDT'),
  status text not null default 'requested'
    check (status in ('requested','approved','rejected','paid','cancelled')),
  seller_note text check (seller_note is null or length(seller_note)<=500),
  admin_note text check (admin_note is null or length(admin_note)<=500),
  transfer_reference text unique,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists seller_payout_requests_seller_created_idx
  on public.seller_payout_requests(seller_id,created_at desc);
create unique index if not exists seller_one_open_payout_request
  on public.seller_payout_requests(seller_id)
  where status in ('requested','approved');

alter table public.seller_payout_requests enable row level security;
drop policy if exists seller_payout_requests_owner_admin_read on public.seller_payout_requests;
create policy seller_payout_requests_owner_admin_read
  on public.seller_payout_requests for select to authenticated
  using (seller_id=(select auth.uid()) or public.is_admin());
revoke all on public.seller_payout_requests from anon,authenticated;
grant select on public.seller_payout_requests to authenticated;

create or replace function public.request_seller_payout(
  p_amount_minor bigint,p_seller_note text default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_role public.account_role;
  v_active boolean;
  v_account uuid;
  v_balance bigint;
  v_reserved bigint;
  v_id uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  select role,is_active into v_role,v_active from public.profiles where id=v_user;
  if not found or v_role <> 'seller' or v_active is distinct from true then
    raise exception 'Active seller account required';
  end if;
  if p_amount_minor is null or p_amount_minor<=0 then
    raise exception 'Payout amount must be positive';
  end if;
  if p_seller_note is not null and length(trim(p_seller_note))>500 then
    raise exception 'Seller note must be 500 characters or fewer';
  end if;

  select id into v_account from public.ledger_accounts
   where seller_id=v_user and account_type='liability' and is_active and currency='BDT'
   for update;
  if v_account is null then raise exception 'No accrued seller payable is available'; end if;

  select coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint
    into v_balance from public.ledger_entries e where e.account_id=v_account;
  select coalesce(sum(amount_minor),0)::bigint into v_reserved
    from public.seller_payout_requests
   where seller_id=v_user and status in ('requested','approved');
  if p_amount_minor > v_balance-v_reserved then
    raise exception 'Requested amount exceeds available accrued payable';
  end if;

  insert into public.seller_payout_requests(seller_id,amount_minor,seller_note)
  values(v_user,p_amount_minor,nullif(trim(p_seller_note),''))
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.request_seller_payout(bigint,text) from public,anon;
grant execute on function public.request_seller_payout(bigint,text) to authenticated;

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
end $$;
revoke all on function public.cancel_seller_payout_request(uuid) from public,anon;
grant execute on function public.cancel_seller_payout_request(uuid) to authenticated;

create or replace function public.admin_review_seller_payout(
  p_request_id uuid,p_action text,p_admin_note text default null,p_transfer_reference text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_request public.seller_payout_requests%rowtype;
  v_account uuid;
  v_clearing uuid;
  v_tx uuid;
  v_balance bigint;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_action is null or p_action not in ('approve','reject','mark_paid') then
    raise exception 'Unsupported payout action';
  end if;
  if p_admin_note is not null and length(trim(p_admin_note))>500 then
    raise exception 'Admin note must be 500 characters or fewer';
  end if;

  select * into v_request from public.seller_payout_requests
   where id=p_request_id for update;
  if not found then raise exception 'Payout request not found'; end if;

  if p_action='approve' then
    if v_request.status<>'requested' then raise exception 'Only requested payouts can be approved'; end if;
    update public.seller_payout_requests
       set status='approved',admin_note=nullif(trim(p_admin_note),''),reviewed_by=auth.uid(),
           reviewed_at=now(),updated_at=now()
     where id=p_request_id;
    return;
  elsif p_action='reject' then
    if v_request.status<>'requested' then raise exception 'Only requested payouts can be rejected'; end if;
    if p_admin_note is null or length(trim(p_admin_note))<5 then
      raise exception 'A rejection reason of at least 5 characters is required';
    end if;
    update public.seller_payout_requests
       set status='rejected',admin_note=nullif(trim(p_admin_note),''),reviewed_by=auth.uid(),
           reviewed_at=now(),updated_at=now()
     where id=p_request_id;
    return;
  end if;

  if v_request.status<>'approved' then raise exception 'Only approved payouts can be marked paid'; end if;
  if p_transfer_reference is null or length(trim(p_transfer_reference))<4
     or length(trim(p_transfer_reference))>200 then
    raise exception 'A verified external transfer reference is required';
  end if;

  select id into v_account from public.ledger_accounts
   where seller_id=v_request.seller_id and account_type='liability' and is_active and currency='BDT'
   for update;
  select id into v_clearing from public.ledger_accounts
   where code='1000' and is_active and currency='BDT';
  if v_account is null or v_clearing is null then
    raise exception 'Seller payable or payment clearing account is missing';
  end if;
  select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
    from public.ledger_entries where account_id=v_account;
  if v_balance<v_request.amount_minor then
    raise exception 'Seller payable ledger balance is insufficient';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values('seller_payout',v_request.id,'Externally verified seller payout '||trim(p_transfer_reference),auth.uid())
  returning id into v_tx;

  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
  values(v_tx,v_account,v_request.amount_minor,0),
        (v_tx,v_clearing,0,v_request.amount_minor);

  if not public.ledger_transaction_is_balanced(v_tx) then
    raise exception 'Payout journal is not balanced';
  end if;

  update public.seller_payout_requests
     set status='paid',transfer_reference=trim(p_transfer_reference),
         admin_note=nullif(trim(p_admin_note),''),reviewed_by=auth.uid(),
         reviewed_at=coalesce(reviewed_at,now()),paid_at=now(),updated_at=now()
   where id=p_request_id;
end $$;
revoke all on function public.admin_review_seller_payout(uuid,text,text,text) from public,anon;
grant execute on function public.admin_review_seller_payout(uuid,text,text,text) to authenticated;
