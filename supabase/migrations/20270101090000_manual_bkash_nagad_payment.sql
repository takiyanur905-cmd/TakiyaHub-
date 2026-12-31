-- Manual bKash/Nagad payment submissions with owner/admin verification.
-- This does not contact a provider or automatically trust customer-supplied references.
begin;

create table if not exists public.manual_payment_submissions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  method text not null check (method in ('bkash','nagad')),
  sender_phone text not null check (sender_phone ~ '^01[3-9][0-9]{8}$'),
  transaction_reference text not null check (length(trim(transaction_reference)) between 4 and 80),
  amount_minor bigint not null check (amount_minor > 0),
  status text not null default 'submitted' check (status in ('submitted','verified','rejected')),
  admin_note text,
  reviewed_by uuid references public.profiles(id) on delete restrict,
  reviewed_at timestamptz,
  payment_record_id uuid references public.payment_records(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint manual_payment_review_consistency check (
    (status='submitted' and reviewed_by is null and reviewed_at is null and payment_record_id is null)
    or (status='verified' and reviewed_by is not null and reviewed_at is not null and payment_record_id is not null)
    or (status='rejected' and reviewed_by is not null and reviewed_at is not null and payment_record_id is null
        and length(trim(coalesce(admin_note,''))) >= 5)
  )
);

create unique index if not exists manual_payment_method_reference_unique
  on public.manual_payment_submissions(method, upper(trim(transaction_reference)));
create unique index if not exists manual_payment_one_open_submission_per_order
  on public.manual_payment_submissions(order_id) where status in ('submitted','verified');
create index if not exists manual_payment_submissions_admin_queue
  on public.manual_payment_submissions(status, created_at desc);

alter table public.manual_payment_submissions enable row level security;
revoke all on public.manual_payment_submissions from public, anon, authenticated;
grant select on public.manual_payment_submissions to authenticated;
drop policy if exists manual_payment_submission_owner_admin_read on public.manual_payment_submissions;
create policy manual_payment_submission_owner_admin_read
  on public.manual_payment_submissions for select to authenticated
  using (customer_id=(select auth.uid()) or public.is_admin());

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

create or replace function public.review_manual_payment(
  p_submission_id uuid,
  p_admin_id uuid,
  p_approve boolean,
  p_note text default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_submission public.manual_payment_submissions%rowtype;
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_provider text;
  v_note text := trim(coalesce(p_note,''));
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted payment review service required';
  end if;
  if p_submission_id is null or p_admin_id is null or p_approve is null then
    raise exception 'Invalid manual payment review request';
  end if;
  if not exists(
    select 1 from public.profiles
    where id=p_admin_id and role='admin' and is_active=true
  ) then
    raise exception 'Active admin reviewer required';
  end if;
  if not p_approve and length(v_note) not between 5 and 500 then
    raise exception 'Rejection reason must contain 5 to 500 characters';
  end if;

  select * into v_submission
    from public.manual_payment_submissions
   where id=p_submission_id
   for update;
  if not found then raise exception 'Manual payment submission not found'; end if;
  if v_submission.status='verified' and p_approve then
    return v_submission.payment_record_id;
  end if;
  if v_submission.status<>'submitted' then
    raise exception 'Manual payment submission is not awaiting review';
  end if;

  select * into v_order from public.orders
   where id=v_submission.order_id for update;
  if not found or v_order.customer_id<>v_submission.customer_id
     or v_order.status<>'pending_payment'
     or v_order.currency<>'BDT'
     or v_order.total_minor<>v_submission.amount_minor then
    raise exception 'Manual payment no longer matches the pending order';
  end if;

  if p_approve then
    v_provider := 'manual_' || v_submission.method;
    v_payment_id := public.record_verified_order_payment(
      v_submission.order_id,
      v_provider,
      v_submission.transaction_reference,
      v_submission.amount_minor,
      v_submission.amount_minor,
      'BDT'
    );
    update public.manual_payment_submissions
       set status='verified', reviewed_by=p_admin_id, reviewed_at=now(),
           admin_note=nullif(v_note,''), payment_record_id=v_payment_id
     where id=p_submission_id;
    return v_payment_id;
  end if;

  update public.manual_payment_submissions
     set status='rejected', reviewed_by=p_admin_id, reviewed_at=now(),
         admin_note=v_note
   where id=p_submission_id;
  return null;
end
$$;

revoke all on function public.review_manual_payment(uuid,uuid,boolean,text)
  from public,anon,authenticated;
grant execute on function public.review_manual_payment(uuid,uuid,boolean,text)
  to service_role;

comment on table public.manual_payment_submissions is
  'Customer-submitted bKash/Nagad references awaiting human statement verification; customer input is never proof of settlement.';
comment on function public.review_manual_payment(uuid,uuid,boolean,text) is
  'Service-only atomic admin review. On approval posts a verified payment and Seller NET journal in the same database transaction.';

commit;
