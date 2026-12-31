-- Server-side kill switch for manual payments. Browser flags alone are not authorization.
begin;

create table if not exists public.manual_payment_settings (
  singleton boolean primary key default true check (singleton is true),
  enabled boolean not null default false,
  business_accounts_verified boolean not null default false,
  bkash_receiver text,
  nagad_receiver text,
  provider_terms_reviewed_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint manual_payment_receiver_format check (
    (bkash_receiver is null or bkash_receiver ~ '^01[3-9][0-9]{8}$')
    and (nagad_receiver is null or nagad_receiver ~ '^01[3-9][0-9]{8}$')
  ),
  constraint manual_payment_enable_requires_business_accounts check (
    not enabled or (
      business_accounts_verified
      and bkash_receiver is not null
      and nagad_receiver is not null
      and provider_terms_reviewed_at is not null
    )
  )
);

insert into public.manual_payment_settings(singleton,enabled,business_accounts_verified)
values(true,false,false)
on conflict(singleton) do nothing;

alter table public.manual_payment_settings enable row level security;
revoke all on public.manual_payment_settings from public,anon,authenticated;
grant all on public.manual_payment_settings to service_role;

create or replace function public.submit_manual_payment(
  p_order_id uuid,
  p_method text,
  p_sender_phone text,
  p_transaction_reference text,
  p_amount_minor bigint
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_id uuid;
  v_reference text := upper(trim(coalesce(p_transaction_reference,'')));
  v_enabled boolean;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'authenticated'
     or auth.uid() is null then
    raise exception 'Signed-in customer required';
  end if;
  if p_order_id is null or p_method not in ('bkash','nagad')
     or p_sender_phone !~ '^01[3-9][0-9]{8}$'
     or v_reference !~ '^[A-Z0-9-]{4,80}$'
     or p_amount_minor is null or p_amount_minor <= 0 then
    raise exception 'Invalid manual payment details';
  end if;

  select (
    enabled and business_accounts_verified and provider_terms_reviewed_at is not null
    and case p_method
      when 'bkash' then bkash_receiver is not null
      when 'nagad' then nagad_receiver is not null
      else false
    end
  ) into v_enabled
  from public.manual_payment_settings
  where singleton=true;
  if coalesce(v_enabled,false) is not true then
    raise exception 'Manual payments are not enabled for an approved business receiving account';
  end if;

  select * into v_order
    from public.orders
   where id=p_order_id and customer_id=auth.uid()
   for update;
  if not found then raise exception 'Customer order not found'; end if;
  if v_order.status <> 'pending_payment' then
    raise exception 'Order is not awaiting payment';
  end if;
  if v_order.currency <> 'BDT' or v_order.total_minor <> p_amount_minor
     or v_order.subtotal_minor <> v_order.total_minor then
    raise exception 'Payment amount does not match the BDT order total';
  end if;
  if exists(select 1 from public.manual_payment_submissions
    where order_id=p_order_id and status in ('submitted','verified')) then
    raise exception 'An active manual payment submission already exists for this order';
  end if;

  insert into public.manual_payment_submissions(
    order_id,customer_id,method,sender_phone,transaction_reference,amount_minor
  ) values (
    p_order_id,auth.uid(),p_method,p_sender_phone,v_reference,p_amount_minor
  ) returning id into v_id;
  return v_id;
end
$$;

revoke all on function public.submit_manual_payment(uuid,text,text,text,bigint)
  from public,anon;
grant execute on function public.submit_manual_payment(uuid,text,text,text,bigint)
  to authenticated;

comment on table public.manual_payment_settings is
  'Server-side manual-payment kill switch. Enable only after provider-eligible business accounts and terms are independently verified.';
comment on function public.submit_manual_payment(uuid,text,text,text,bigint) is
  'Customer submission is rejected unless server-side payment settings confirm eligible business receiving accounts and reviewed provider terms.';

commit;
