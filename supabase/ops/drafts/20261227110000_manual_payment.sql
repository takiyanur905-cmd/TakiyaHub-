-- Manual bKash/Nagad payment submissions and atomic Admin confirmation.
-- Draft migration: apply only to a disposable full-schema database after review.
begin;

create table if not exists public.manual_payment_provider_settings (
  provider text primary key check (provider in ('bkash','nagad')),
  enabled boolean not null default false,
  account_type text not null check (length(trim(account_type)) between 3 and 40),
  recipient_name text,
  account_number_ciphertext text,
  approval_reference text,
  approved_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint manual_payment_provider_approval_guard check (
    enabled = false or (
      recipient_name is not null
      and length(trim(recipient_name)) between 2 and 100
      and account_number_ciphertext is not null
      and length(account_number_ciphertext) >= 32
      and approval_reference is not null
      and length(trim(approval_reference)) between 3 and 200
      and approved_at is not null
    )
  )
);

create table if not exists public.manual_payment_submissions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  provider text not null references public.manual_payment_provider_settings(provider),
  transaction_id_normalized text not null
    check (length(trim(transaction_id_normalized)) between 4 and 100),
  sender_last4 text check (sender_last4 is null or sender_last4 ~ '^[0-9]{4}$'),
  claimed_amount_minor bigint not null check (claimed_amount_minor > 0),
  claimed_at timestamptz not null,
  status text not null default 'submitted'
    check (status in ('submitted','approved','rejected','needs_review')),
  reviewed_by uuid references public.profiles(id) on delete restrict,
  reviewed_at timestamptz,
  review_reason text check (review_reason is null or length(review_reason) <= 1000),
  payment_record_id uuid references public.payment_records(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint manual_payment_review_metadata_guard check (
    (status='submitted' and reviewed_by is null and reviewed_at is null and payment_record_id is null)
    or
    (status='needs_review' and reviewed_by is not null and reviewed_at is not null and payment_record_id is null)
    or
    (status='rejected' and reviewed_by is not null and reviewed_at is not null and payment_record_id is null)
    or
    (status='approved' and reviewed_by is not null and reviewed_at is not null and payment_record_id is not null)
  )
);

create unique index if not exists manual_payment_transaction_unique
  on public.manual_payment_submissions(provider, transaction_id_normalized);
create unique index if not exists manual_payment_one_active_order
  on public.manual_payment_submissions(order_id)
  where status in ('submitted','needs_review');
create unique index if not exists manual_payment_one_approved_per_order
  on public.manual_payment_submissions(order_id)
  where status='approved';
create index if not exists manual_payment_review_queue_idx
  on public.manual_payment_submissions(status, created_at)
  where status in ('submitted','needs_review');

create table if not exists public.manual_payment_audit_events (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null references public.manual_payment_submissions(id) on delete restrict,
  actor_id uuid not null references public.profiles(id) on delete restrict,
  event_type text not null check (event_type in ('submitted','approved','rejected','needs_review')),
  reason text check (reason is null or length(reason) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists manual_payment_audit_submission_idx
  on public.manual_payment_audit_events(submission_id, created_at);

alter table public.manual_payment_provider_settings enable row level security;
alter table public.manual_payment_submissions enable row level security;
alter table public.manual_payment_audit_events enable row level security;

revoke all on public.manual_payment_provider_settings from public, anon, authenticated;
revoke all on public.manual_payment_submissions from public, anon, authenticated;
revoke all on public.manual_payment_audit_events from public, anon, authenticated;
grant all on public.manual_payment_provider_settings to service_role;
grant all on public.manual_payment_submissions to service_role;
grant all on public.manual_payment_audit_events to service_role;

comment on table public.manual_payment_provider_settings is
  'Server-only provider approval/configuration. Disabled by default; account number must be encrypted before storage.';
comment on table public.manual_payment_submissions is
  'Server-only customer payment claims. A claim is never proof of payment.';
comment on table public.manual_payment_audit_events is
  'Append-only audit trail for manual payment submissions and Admin decisions.';

create or replace function public.reject_manual_payment_audit_mutation()
returns trigger language plpgsql set search_path = ''
as $$
begin
  raise exception 'Manual payment audit history is append-only';
end
$$;
revoke all on function public.reject_manual_payment_audit_mutation() from public, anon, authenticated;
drop trigger if exists manual_payment_audit_immutable on public.manual_payment_audit_events;
create trigger manual_payment_audit_immutable
before update or delete on public.manual_payment_audit_events
for each row execute function public.reject_manual_payment_audit_mutation();


-- Atomically create the customer claim and its audit event. Caller identity,
-- order ownership, provider enablement, amount and uniqueness are rechecked here.
create or replace function public.submit_manual_payment_claim(
  p_order_id uuid,
  p_customer_id uuid,
  p_provider text,
  p_transaction_id text,
  p_sender_last4 text,
  p_claimed_amount_minor bigint,
  p_claimed_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $
declare
  v_order public.orders%rowtype;
  v_submission_id uuid;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted payment submission backend required';
  end if;
  if p_order_id is null or p_customer_id is null
     or p_provider not in ('bkash','nagad')
     or p_transaction_id is null
     or length(trim(p_transaction_id)) not between 4 and 100
     or trim(p_transaction_id) !~ '^[A-Z0-9-]+
-- authenticates an active Admin and the Admin confirms the wallet statement.
create or replace function public.finalize_manual_payment_review(
  p_submission_id uuid,
  p_decision text,
  p_review_reason text,
  p_receiver_matches boolean,
  p_verified_amount_minor bigint,
  p_reviewer_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_submission public.manual_payment_submissions%rowtype;
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_reviewer_role public.account_role;
  v_reviewer_active boolean;
  v_now timestamptz := now();
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted payment review backend required';
  end if;
  if p_reviewer_id is null then raise exception 'Admin reviewer is required'; end if;
  select role,is_active into v_reviewer_role,v_reviewer_active
    from public.profiles where id=p_reviewer_id;
  if not found or v_reviewer_role <> 'admin' or v_reviewer_active is distinct from true then
    raise exception 'Active Admin reviewer required';
  end if;
  if p_submission_id is null
     or p_decision is null
     or p_decision not in ('approve','reject','needs_review')
     or p_review_reason is null
     or length(p_review_reason) > 1000 then
    raise exception 'Invalid review request';
  end if;

  select * into v_submission
    from public.manual_payment_submissions
   where id=p_submission_id
   for update;
  if not found then raise exception 'Payment submission not found'; end if;

  if v_submission.status='approved' then
    if p_decision='approve' then
      return v_submission.payment_record_id;
    end if;
    raise exception 'Approved payment cannot be changed by this workflow';
  end if;
  if v_submission.status in ('rejected') then
    raise exception 'Rejected submission is final';
  end if;
  if v_submission.status not in ('submitted','needs_review') then
    raise exception 'Submission is not eligible for review';
  end if;

  select * into v_order from public.orders where id=v_submission.order_id for update;
  if not found or v_order.customer_id <> v_submission.customer_id then
    raise exception 'Submission order ownership mismatch';
  end if;
  if v_order.currency <> 'BDT' then raise exception 'Unsupported order currency'; end if;

  if p_decision='approve' then
    if p_receiver_matches is distinct from true
       or p_verified_amount_minor is null
       or p_verified_amount_minor <> v_order.total_minor
       or v_submission.claimed_amount_minor <> v_order.total_minor
       or v_order.status <> 'pending_payment' then
      raise exception 'Wallet receiver, amount, customer claim, or order status does not match';
    end if;

    v_payment_id := public.record_verified_order_payment(
      v_order.id,
      'manual_' || v_submission.provider,
      v_submission.transaction_id_normalized,
      v_order.total_minor,
      0,
      'BDT'
    );

    update public.manual_payment_submissions
       set status='approved', reviewed_by=p_reviewer_id, reviewed_at=v_now,
           review_reason=nullif(trim(p_review_reason),''), payment_record_id=v_payment_id,
           updated_at=v_now
     where id=v_submission.id;
    insert into public.manual_payment_audit_events(submission_id,actor_id,event_type,reason)
    values(v_submission.id,p_reviewer_id,'approved',nullif(trim(p_review_reason),''));
    return v_payment_id;
  end if;

  update public.manual_payment_submissions
     set status=p_decision, reviewed_by=auth.uid(), reviewed_at=v_now,
         review_reason=trim(p_review_reason), updated_at=v_now
   where id=v_submission.id;
  insert into public.manual_payment_audit_events(submission_id,actor_id,event_type,reason)
  values(v_submission.id,p_reviewer_id,p_decision,trim(p_review_reason));
  return null;
end
$$;

revoke all on function public.finalize_manual_payment_review(uuid,text,text,boolean,bigint,uuid)
  from public, anon, authenticated;
grant execute on function public.finalize_manual_payment_review(uuid,text,text,boolean,bigint,uuid)
  to service_role;

insert into public.manual_payment_provider_settings(provider,enabled,account_type)
values ('bkash',false,'unverified'),('nagad',false,'unverified')
on conflict(provider) do nothing;

commit;

     or (p_sender_last4 is not null and p_sender_last4 !~ '^[0-9]{4}
-- authenticates an active Admin and the Admin confirms the wallet statement.
create or replace function public.finalize_manual_payment_review(
  p_submission_id uuid,
  p_decision text,
  p_review_reason text,
  p_receiver_matches boolean,
  p_verified_amount_minor bigint,
  p_reviewer_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_submission public.manual_payment_submissions%rowtype;
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_reviewer_role public.account_role;
  v_reviewer_active boolean;
  v_now timestamptz := now();
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted payment review backend required';
  end if;
  if p_reviewer_id is null then raise exception 'Admin reviewer is required'; end if;
  select role,is_active into v_reviewer_role,v_reviewer_active
    from public.profiles where id=p_reviewer_id;
  if not found or v_reviewer_role <> 'admin' or v_reviewer_active is distinct from true then
    raise exception 'Active Admin reviewer required';
  end if;
  if p_submission_id is null
     or p_decision not in ('approve','reject','needs_review')
     or p_review_reason is null
     or length(p_review_reason) > 1000 then
    raise exception 'Invalid review request';
  end if;

  select * into v_submission
    from public.manual_payment_submissions
   where id=p_submission_id
   for update;
  if not found then raise exception 'Payment submission not found'; end if;

  if v_submission.status='approved' then
    if p_decision='approve' then
      return v_submission.payment_record_id;
    end if;
    raise exception 'Approved payment cannot be changed by this workflow';
  end if;
  if v_submission.status in ('rejected') then
    raise exception 'Rejected submission is final';
  end if;
  if v_submission.status not in ('submitted','needs_review') then
    raise exception 'Submission is not eligible for review';
  end if;

  select * into v_order from public.orders where id=v_submission.order_id for update;
  if not found or v_order.customer_id <> v_submission.customer_id then
    raise exception 'Submission order ownership mismatch';
  end if;
  if v_order.currency <> 'BDT' then raise exception 'Unsupported order currency'; end if;

  if p_decision='approve' then
    if p_receiver_matches is distinct from true
       or p_verified_amount_minor is null
       or p_verified_amount_minor <> v_order.total_minor
       or v_submission.claimed_amount_minor <> v_order.total_minor
       or v_order.status <> 'pending_payment' then
      raise exception 'Wallet receiver, amount, customer claim, or order status does not match';
    end if;

    v_payment_id := public.record_verified_order_payment(
      v_order.id,
      'manual_' || v_submission.provider,
      v_submission.transaction_id_normalized,
      v_order.total_minor,
      0,
      'BDT'
    );

    update public.manual_payment_submissions
       set status='approved', reviewed_by=p_reviewer_id, reviewed_at=v_now,
           review_reason=nullif(trim(p_review_reason),''), payment_record_id=v_payment_id,
           updated_at=v_now
     where id=v_submission.id;
    insert into public.manual_payment_audit_events(submission_id,actor_id,event_type,reason)
    values(v_submission.id,p_reviewer_id,'approved',nullif(trim(p_review_reason),''));
    return v_payment_id;
  end if;

  update public.manual_payment_submissions
     set status=p_decision, reviewed_by=auth.uid(), reviewed_at=v_now,
         review_reason=trim(p_review_reason), updated_at=v_now
   where id=v_submission.id;
  insert into public.manual_payment_audit_events(submission_id,actor_id,event_type,reason)
  values(v_submission.id,p_reviewer_id,p_decision,trim(p_review_reason));
  return null;
end
$$;

revoke all on function public.finalize_manual_payment_review(uuid,text,text,boolean,bigint,uuid)
  from public, anon, authenticated;
grant execute on function public.finalize_manual_payment_review(uuid,text,text,boolean,bigint)
  to service_role;

commit;
)
     or p_claimed_amount_minor is null or p_claimed_amount_minor <= 0
     or p_claimed_at is null then
    raise exception 'Invalid manual payment submission';
  end if;
  if not exists(select 1 from public.profiles
    where id=p_customer_id and role='customer' and is_active=true) then
    raise exception 'Active customer account required';
  end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.customer_id<>p_customer_id then
    raise exception 'Order not found';
  end if;
  if v_order.status<>'pending_payment' or v_order.currency<>'BDT'
     or v_order.total_minor<>p_claimed_amount_minor then
    raise exception 'Order status or claimed amount does not match';
  end if;
  if not exists(select 1 from public.manual_payment_provider_settings
    where provider=p_provider and enabled=true and approved_at is not null
      and approval_reference is not null and recipient_name is not null) then
    raise exception 'Payment provider is not approved and enabled';
  end if;

  insert into public.manual_payment_submissions(
    order_id,customer_id,provider,transaction_id_normalized,sender_last4,
    claimed_amount_minor,claimed_at,status
  ) values (
    p_order_id,p_customer_id,p_provider,upper(trim(p_transaction_id)),p_sender_last4,
    p_claimed_amount_minor,p_claimed_at,'submitted'
  ) returning id into v_submission_id;

  insert into public.manual_payment_audit_events(submission_id,actor_id,event_type)
  values(v_submission_id,p_customer_id,'submitted');
  return v_submission_id;
end
$;
revoke all on function public.submit_manual_payment_claim(uuid,uuid,text,text,text,bigint,timestamptz)
  from public,anon,authenticated;
grant execute on function public.submit_manual_payment_claim(uuid,uuid,text,text,text,bigint,timestamptz)
  to service_role;

-- Service-role only. This function is called only after the Edge Function
-- authenticates an active Admin and the Admin confirms the wallet statement.
create or replace function public.finalize_manual_payment_review(
  p_submission_id uuid,
  p_decision text,
  p_review_reason text,
  p_receiver_matches boolean,
  p_verified_amount_minor bigint,
  p_reviewer_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_submission public.manual_payment_submissions%rowtype;
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_reviewer_role public.account_role;
  v_reviewer_active boolean;
  v_now timestamptz := now();
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted payment review backend required';
  end if;
  if p_reviewer_id is null then raise exception 'Admin reviewer is required'; end if;
  select role,is_active into v_reviewer_role,v_reviewer_active
    from public.profiles where id=p_reviewer_id;
  if not found or v_reviewer_role <> 'admin' or v_reviewer_active is distinct from true then
    raise exception 'Active Admin reviewer required';
  end if;
  if p_submission_id is null
     or p_decision not in ('approve','reject','needs_review')
     or p_review_reason is null
     or length(p_review_reason) > 1000 then
    raise exception 'Invalid review request';
  end if;

  select * into v_submission
    from public.manual_payment_submissions
   where id=p_submission_id
   for update;
  if not found then raise exception 'Payment submission not found'; end if;

  if v_submission.status='approved' then
    if p_decision='approve' then
      return v_submission.payment_record_id;
    end if;
    raise exception 'Approved payment cannot be changed by this workflow';
  end if;
  if v_submission.status in ('rejected') then
    raise exception 'Rejected submission is final';
  end if;
  if v_submission.status not in ('submitted','needs_review') then
    raise exception 'Submission is not eligible for review';
  end if;

  select * into v_order from public.orders where id=v_submission.order_id for update;
  if not found or v_order.customer_id <> v_submission.customer_id then
    raise exception 'Submission order ownership mismatch';
  end if;
  if v_order.currency <> 'BDT' then raise exception 'Unsupported order currency'; end if;

  if p_decision='approve' then
    if p_receiver_matches is distinct from true
       or p_verified_amount_minor is null
       or p_verified_amount_minor <> v_order.total_minor
       or v_submission.claimed_amount_minor <> v_order.total_minor
       or v_order.status <> 'pending_payment' then
      raise exception 'Wallet receiver, amount, customer claim, or order status does not match';
    end if;

    v_payment_id := public.record_verified_order_payment(
      v_order.id,
      'manual_' || v_submission.provider,
      v_submission.transaction_id_normalized,
      v_order.total_minor,
      0,
      'BDT'
    );

    update public.manual_payment_submissions
       set status='approved', reviewed_by=p_reviewer_id, reviewed_at=v_now,
           review_reason=nullif(trim(p_review_reason),''), payment_record_id=v_payment_id,
           updated_at=v_now
     where id=v_submission.id;
    insert into public.manual_payment_audit_events(submission_id,actor_id,event_type,reason)
    values(v_submission.id,p_reviewer_id,'approved',nullif(trim(p_review_reason),''));
    return v_payment_id;
  end if;

  update public.manual_payment_submissions
     set status=p_decision, reviewed_by=auth.uid(), reviewed_at=v_now,
         review_reason=trim(p_review_reason), updated_at=v_now
   where id=v_submission.id;
  insert into public.manual_payment_audit_events(submission_id,actor_id,event_type,reason)
  values(v_submission.id,p_reviewer_id,p_decision,trim(p_review_reason));
  return null;
end
$$;

revoke all on function public.finalize_manual_payment_review(uuid,text,text,boolean,bigint,uuid)
  from public, anon, authenticated;
grant execute on function public.finalize_manual_payment_review(uuid,text,text,boolean,bigint)
  to service_role;

commit;
