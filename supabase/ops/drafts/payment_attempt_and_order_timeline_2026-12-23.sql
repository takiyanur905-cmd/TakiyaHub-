-- PAYMENT ATTEMPT + CUSTOMER ORDER TIMELINE — REVIEW DRAFT ONLY.
-- Disposable PostgreSQL CI only. Do not apply to hosted Supabase.
-- Provider-specific checkout creation and signature verification remain external
-- backend responsibilities; this schema never accepts a browser "paid" claim.
-- No provider secrets, raw webhook bodies, or payment credentials are stored here.

begin;

create table if not exists public.payment_attempts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  provider text not null check (length(trim(provider)) between 2 and 40),
  idempotency_key text not null check (length(trim(idempotency_key)) between 8 and 200),
  amount_minor bigint not null check (amount_minor > 0),
  currency char(3) not null default 'BDT' check (currency='BDT'),
  status text not null default 'created'
    check (status in ('created','pending','succeeded','failed','expired','cancelled','reconciliation_required')),
  checkout_reference text,
  expires_at timestamptz not null default (now()+interval '15 minutes'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (checkout_reference is null or length(trim(checkout_reference)) between 3 and 200)
);

create unique index if not exists payment_attempts_provider_idempotency_uq
  on public.payment_attempts(provider,idempotency_key);
create unique index if not exists payment_attempts_provider_checkout_ref_uq
  on public.payment_attempts(provider,checkout_reference)
  where checkout_reference is not null;
create unique index if not exists payment_attempts_one_active_per_order_uq
  on public.payment_attempts(order_id)
  where status in ('created','pending');
create index if not exists payment_attempts_customer_created_idx
  on public.payment_attempts(customer_id,created_at desc);

create table if not exists public.payment_provider_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (length(trim(provider)) between 2 and 40),
  provider_event_id text not null check (length(trim(provider_event_id)) between 3 and 200),
  payment_attempt_id uuid references public.payment_attempts(id) on delete restrict,
  event_type text not null check (length(trim(event_type)) between 2 and 100),
  payload_sha256 text not null check (payload_sha256 ~ '^[0-9a-fA-F]{64}$'),
  processing_status text not null default 'received'
    check (processing_status in ('received','processed','rejected')),
  outcome_note text,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  unique(provider,provider_event_id)
);

create index if not exists payment_provider_events_attempt_time_idx
  on public.payment_provider_events(payment_attempt_id,received_at desc);

alter table public.payment_attempts enable row level security;
alter table public.payment_provider_events enable row level security;
revoke all on public.payment_attempts,public.payment_provider_events
  from public,anon,authenticated;

-- Only a trusted backend using service_role may create a payment attempt.
-- Amount and currency are copied from the locked order, never caller supplied.
create or replace function public.create_payment_attempt(
  p_order_id uuid,
  p_customer_id uuid,
  p_provider text,
  p_idempotency_key text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.orders%rowtype;
  v_existing public.payment_attempts%rowtype;
  v_id uuid;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;
  if p_order_id is null or p_customer_id is null
     or length(trim(coalesce(p_provider,''))) not between 2 and 40
     or length(trim(coalesce(p_idempotency_key,''))) not between 8 and 200 then
    raise exception 'Valid order, customer, provider and idempotency key are required';
  end if;

  -- Global lock order is order -> payment attempt. Cancellation and webhook
  -- processing use the same order to avoid deadlocks and late-success races.
  select * into v_order from public.orders
   where id=p_order_id for update;
  if not found or v_order.customer_id<>p_customer_id then
    raise exception 'Order/customer ownership mismatch';
  end if;

  select * into v_existing from public.payment_attempts
   where provider=trim(p_provider) and idempotency_key=trim(p_idempotency_key)
   for update;
  if found then
    if v_existing.order_id<>p_order_id or v_existing.customer_id<>p_customer_id then
      raise exception 'Idempotency key is already bound to another order';
    end if;
    return v_existing.id;
  end if;

  if v_order.status<>'pending_payment' then
    raise exception 'Only pending-payment orders can start checkout';
  end if;
  if v_order.currency<>'BDT' or v_order.total_minor<=0 then
    raise exception 'Only positive BDT orders can start checkout';
  end if;
  if not exists(select 1 from public.profiles p
    where p.id=p_customer_id and p.role='customer' and p.is_active=true) then
    raise exception 'Active customer account required';
  end if;

  update public.payment_attempts
     set status='expired',updated_at=now()
   where order_id=p_order_id and status in ('created','pending')
     and expires_at<=now();

  if exists(select 1 from public.payment_attempts
    where order_id=p_order_id and status='reconciliation_required') then
    raise exception 'Order has a payment requiring manual reconciliation';
  end if;

  insert into public.payment_attempts(
    order_id,customer_id,provider,idempotency_key,amount_minor,currency,status
  ) values (
    v_order.id,p_customer_id,trim(p_provider),trim(p_idempotency_key),
    v_order.total_minor,v_order.currency,'created'
  )
  on conflict(provider,idempotency_key) do nothing
  returning id into v_id;

  if v_id is null then
    select * into v_existing from public.payment_attempts
     where provider=trim(p_provider) and idempotency_key=trim(p_idempotency_key)
     for update;
    if v_existing.order_id<>p_order_id or v_existing.customer_id<>p_customer_id then
      raise exception 'Idempotency key is already bound to another order';
    end if;
    return v_existing.id;
  end if;
  return v_id;
end;
$function$;

-- Persist the provider checkout reference only after the backend successfully
-- creates the hosted checkout session. No checkout URL or secret is persisted.
create or replace function public.record_payment_attempt_checkout(
  p_attempt_id uuid,
  p_checkout_reference text,
  p_expires_at timestamptz
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_attempt public.payment_attempts%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;
  if p_attempt_id is null
     or length(trim(coalesce(p_checkout_reference,''))) not between 3 and 200
     or p_expires_at is null or p_expires_at<=now()
     or p_expires_at>now()+interval '24 hours' then
    raise exception 'Valid checkout reference and expiry are required';
  end if;
  select * into v_attempt from public.payment_attempts
   where id=p_attempt_id for update;
  if not found then raise exception 'Payment attempt not found'; end if;

  if v_attempt.status='pending'
     and v_attempt.checkout_reference=trim(p_checkout_reference)
     and v_attempt.expires_at=p_expires_at then
    return;
  end if;
  if v_attempt.status<>'created' or v_attempt.checkout_reference is not null then
    raise exception 'Payment attempt is not awaiting checkout details';
  end if;

  update public.payment_attempts
     set status='pending',
         checkout_reference=trim(p_checkout_reference),
         expires_at=p_expires_at,
         updated_at=now()
   where id=v_attempt.id;
end;
$function$;

-- The provider-specific backend must verify the signature against the exact raw
-- request bytes before calling this function. Only its service_role credential
-- can assert p_signature_verified. This function stores only a SHA-256 digest.
-- Late success after cancellation/expiry is flagged for reconciliation, never
-- silently converted into a paid order.
create or replace function public.record_payment_provider_event(
  p_provider text,
  p_provider_event_id text,
  p_attempt_id uuid,
  p_event_type text,
  p_payload_sha256 text,
  p_signature_verified boolean,
  p_success boolean,
  p_provider_reference text,
  p_amount_minor bigint,
  p_currency text
) returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_event_id uuid;
  v_existing public.payment_provider_events%rowtype;
  v_attempt public.payment_attempts%rowtype;
  v_order public.orders%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;
  if p_signature_verified is distinct from true then
    raise exception 'Provider webhook signature verification required';
  end if;
  if p_success is null then raise exception 'Provider event outcome is required'; end if;
  if length(trim(coalesce(p_provider,''))) not between 2 and 40
     or length(trim(coalesce(p_provider_event_id,''))) not between 3 and 200
     or p_attempt_id is null
     or length(trim(coalesce(p_event_type,''))) not between 2 and 100
     or coalesce(p_payload_sha256,'') !~ '^[0-9a-fA-F]{64}$' then
    raise exception 'Invalid provider event envelope';
  end if;

  -- Lock order first, then attempt, matching customer cancellation and
  -- checkout creation. Read order_id once, then revalidate after both locks.
  select * into v_attempt from public.payment_attempts
   where id=p_attempt_id and provider=trim(p_provider);
  if not found then raise exception 'Unknown payment attempt or provider mismatch'; end if;

  select * into v_order from public.orders
   where id=v_attempt.order_id for update;
  if not found then raise exception 'Payment attempt order is missing'; end if;

  select * into v_attempt from public.payment_attempts
   where id=p_attempt_id and provider=trim(p_provider)
   for update;
  if not found or v_attempt.order_id<>v_order.id then
    raise exception 'Payment attempt changed during event processing';
  end if;

  insert into public.payment_provider_events(
    provider,provider_event_id,payment_attempt_id,event_type,payload_sha256
  ) values (
    trim(p_provider),trim(p_provider_event_id),p_attempt_id,
    trim(p_event_type),lower(p_payload_sha256)
  )
  on conflict(provider,provider_event_id) do nothing
  returning id into v_event_id;

  if v_event_id is null then
    select * into v_existing from public.payment_provider_events
     where provider=trim(p_provider)
       and provider_event_id=trim(p_provider_event_id);
    if v_existing.payload_sha256<>lower(p_payload_sha256)
       or v_existing.payment_attempt_id<>p_attempt_id then
      raise exception 'Provider event ID payload or attempt mismatch';
    end if;
    return false;
  end if;

  if p_success is true then
    if v_attempt.status<>'pending'
       or v_order.status<>'pending_payment'
       or p_provider_reference is null
       or length(trim(p_provider_reference)) not between 3 and 200
       or p_amount_minor is distinct from v_attempt.amount_minor
       or upper(trim(coalesce(p_currency,'')))<>v_attempt.currency::text then
      -- A contradictory/late success freezes any other open checkout for
      -- this order before marking the old attempt for manual reconciliation.
      update public.payment_attempts
         set status='cancelled',updated_at=now()
       where order_id=v_order.id and id<>v_attempt.id
         and status in ('created','pending');
      if v_attempt.status in ('created','pending','expired','cancelled','failed') then
        update public.payment_attempts
           set status='reconciliation_required',updated_at=now()
         where id=v_attempt.id;
      end if;
      update public.payment_provider_events
         set processing_status='rejected',
             outcome_note='Late, mismatched, or non-payable success requires manual reconciliation',
             processed_at=now()
       where id=v_event_id;
      return false;
    end if;

    begin
      perform public.record_verified_order_payment(
        v_attempt.order_id,
        v_attempt.provider,
        trim(p_provider_reference),
        v_attempt.amount_minor,
        v_attempt.amount_minor,
        v_attempt.currency::text
      );
    exception when others then
      update public.payment_attempts
         set status='reconciliation_required',updated_at=now()
       where id=v_attempt.id;
      update public.payment_provider_events
         set processing_status='rejected',
             outcome_note='Trusted payment posting rejected; manual reconciliation required',
             processed_at=now()
       where id=v_event_id;
      return false;
    end;

    update public.payment_attempts
       set status='cancelled',updated_at=now()
     where order_id=v_order.id and id<>v_attempt.id
       and status in ('created','pending');
    update public.payment_attempts
       set status='succeeded',updated_at=now()
     where id=v_attempt.id;
    update public.payment_provider_events
       set processing_status='processed',
           outcome_note='Verified payment posted exactly once',
           processed_at=now()
     where id=v_event_id;
    return true;
  end if;

  if v_attempt.status in ('created','pending') then
    update public.payment_attempts
       set status='failed',updated_at=now()
     where id=v_attempt.id;
    update public.payment_provider_events
       set processing_status='processed',
           outcome_note='Provider reported payment failure',
           processed_at=now()
     where id=v_event_id;
    return true;
  end if;

  update public.payment_provider_events
     set processing_status='rejected',
         outcome_note='Failure event arrived after attempt left a payable state',
         processed_at=now()
   where id=v_event_id;
  return false;
end;
$function$;

-- Customers may see only their own order status history. Provider references,
-- payment attempts, webhook digests and ledger rows remain private.
create or replace function public.get_my_order_timeline(p_order_id uuid)
returns table(
  order_id uuid,
  order_number text,
  order_status public.order_status,
  total_minor bigint,
  currency char(3),
  order_created_at timestamptz,
  old_status public.order_status,
  new_status public.order_status,
  changed_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p
    where p.id=v_actor and p.role='customer' and p.is_active=true) then
    raise exception 'Active customer account required';
  end if;

  return query
  select o.id,o.order_number,o.status,o.total_minor,o.currency,o.created_at,
         e.old_status,e.new_status,e.changed_at
    from public.orders o
    left join public.order_status_events e on e.order_id=o.id
   where o.id=p_order_id and o.customer_id=v_actor
   order by e.changed_at nulls first;
end;
$function$;

-- Customer cancellation marks all active checkout attempts cancelled in the
-- same transaction. The webhook path locks order then attempt and will flag a
-- later provider success for manual reconciliation instead of reviving the order.
create or replace function public.cancel_unpaid_order(p_order_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.orders
     set status='cancelled',updated_at=now()
   where id=p_order_id
     and customer_id=auth.uid()
     and status='pending_payment';
  get diagnostics v_count = row_count;
  if v_count=1 then
    update public.payment_attempts
       set status='cancelled',updated_at=now()
     where order_id=p_order_id and status in ('created','pending');
  end if;
  return v_count=1;
end;
$function$;

revoke all on function public.cancel_unpaid_order(uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.cancel_unpaid_order(uuid) to authenticated;



-- Admin-only reconciliation queue for late or contradictory provider events.
-- Admin resolution never marks an order paid; only a verified provider event
-- can post payment and Seller NET through record_verified_order_payment().
create table if not exists public.payment_attempt_reconciliation_events (
  id uuid primary key default gen_random_uuid(),
  payment_attempt_id uuid not null references public.payment_attempts(id) on delete restrict,
  actor_id uuid not null references public.profiles(id) on delete restrict,
  resolution text not null check (resolution in ('not_captured','externally_refunded')),
  reason text not null check (length(trim(reason)) between 5 and 500),
  evidence_reference text,
  created_at timestamptz not null default now(),
  check (evidence_reference is null or length(trim(evidence_reference)) between 8 and 200),
  check (resolution<>'externally_refunded' or evidence_reference is not null)
);
create index if not exists payment_attempt_reconciliation_events_attempt_idx
  on public.payment_attempt_reconciliation_events(payment_attempt_id,created_at desc);
alter table public.payment_attempt_reconciliation_events enable row level security;
revoke all on public.payment_attempt_reconciliation_events from public,anon,authenticated;
grant select on public.payment_attempt_reconciliation_events to authenticated;
drop policy if exists payment_attempt_reconciliation_events_admin_read
  on public.payment_attempt_reconciliation_events;
create policy payment_attempt_reconciliation_events_admin_read
  on public.payment_attempt_reconciliation_events
  for select to authenticated using (public.is_admin());

create or replace function public.get_admin_payment_reconciliation_queue()
returns table(
  payment_attempt_id uuid,
  order_id uuid,
  order_number text,
  customer_id uuid,
  order_status public.order_status,
  provider text,
  checkout_reference text,
  amount_minor bigint,
  currency char(3),
  created_at timestamptz,
  expires_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  return query
  select pa.id,o.id,o.order_number,o.customer_id,o.status,
         pa.provider,pa.checkout_reference,pa.amount_minor,pa.currency,
         pa.created_at,pa.expires_at
    from public.payment_attempts pa
    join public.orders o on o.id=pa.order_id
   where pa.status='reconciliation_required'
   order by pa.updated_at asc,pa.id;
end;
$function$;

create or replace function public.admin_resolve_payment_attempt_reconciliation(
  p_attempt_id uuid,
  p_resolution text,
  p_reason text,
  p_evidence_reference text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_order_id uuid;
  v_order public.orders%rowtype;
  v_attempt public.payment_attempts%rowtype;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if p_attempt_id is null or p_resolution is null
     or p_resolution not in ('not_captured','externally_refunded')
     or length(trim(coalesce(p_reason,''))) not between 5 and 500
     or (p_resolution='externally_refunded'
         and length(trim(coalesce(p_evidence_reference,''))) not between 8 and 200)
     or (p_evidence_reference is not null
         and length(trim(p_evidence_reference)) not between 8 and 200) then
    raise exception 'A valid resolution, reason and required evidence reference are needed';
  end if;

  select order_id into v_order_id from public.payment_attempts
   where id=p_attempt_id;
  if v_order_id is null then raise exception 'Payment attempt not found'; end if;
  select * into v_order from public.orders where id=v_order_id for update;
  if not found then raise exception 'Payment attempt order is missing'; end if;
  select * into v_attempt from public.payment_attempts
   where id=p_attempt_id for update;
  if not found or v_attempt.status<>'reconciliation_required' then
    raise exception 'Payment attempt is not awaiting reconciliation';
  end if;
  if exists(select 1 from public.payment_records where order_id=v_order.id) then
    raise exception 'A posted payment exists; use the payment/refund accounting workflow instead';
  end if;

  if p_resolution='not_captured' then
    if v_order.status='pending_payment' then
      update public.payment_attempts
         set status='failed',updated_at=now()
       where id=v_attempt.id;
    elsif v_order.status='cancelled' then
      update public.payment_attempts
         set status='cancelled',updated_at=now()
       where id=v_attempt.id;
    else
      raise exception 'Order state is not eligible for not-captured resolution';
    end if;
  else
    if v_order.status='pending_payment' then
      update public.orders set status='cancelled',updated_at=now()
       where id=v_order.id;
    elsif v_order.status<>'cancelled' then
      raise exception 'Order state is not eligible for externally-refunded resolution';
    end if;
    update public.payment_attempts
       set status='cancelled',updated_at=now()
     where id=v_attempt.id;
  end if;

  insert into public.payment_attempt_reconciliation_events(
    payment_attempt_id,actor_id,resolution,reason,evidence_reference
  ) values (
    v_attempt.id,v_actor,p_resolution,trim(p_reason),
    nullif(trim(coalesce(p_evidence_reference,'')),'')
  );
end;
$function$;



-- Idempotent customer order creation prevents duplicate orders on retry/double
-- submission. The existing create_order() remains the authoritative price and
-- seller resolver; this wrapper stores only a per-customer request key/hash.
create table if not exists public.order_creation_requests (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.profiles(id) on delete restrict,
  idempotency_key text not null check (length(trim(idempotency_key)) between 8 and 200),
  payload_hash text not null check (payload_hash ~ '^[0-9a-f]{32}(uuid,uuid,text,text)
  from public,anon,authenticated,service_role;
revoke all on function public.record_payment_attempt_checkout(uuid,text,timestamptz)
  from public,anon,authenticated,service_role;
revoke all on function public.record_payment_provider_event(text,text,uuid,text,text,boolean,boolean,text,bigint,text)
  from public,anon,authenticated,service_role;
revoke all on function public.get_my_order_timeline(uuid)
  from public,anon,service_role;
grant execute on function public.create_payment_attempt(uuid,uuid,text,text) to service_role;
grant execute on function public.record_payment_attempt_checkout(uuid,text,timestamptz) to service_role;
grant execute on function public.record_payment_provider_event(text,text,uuid,text,text,boolean,boolean,text,bigint,text) to service_role;
grant execute on function public.get_my_order_timeline(uuid) to authenticated;


revoke all on function public.get_admin_payment_reconciliation_queue()
  from public,anon,service_role;
revoke all on function public.admin_resolve_payment_attempt_reconciliation(uuid,text,text,text)
  from public,anon,service_role;
grant execute on function public.get_admin_payment_reconciliation_queue()
  to authenticated;
grant execute on function public.admin_resolve_payment_attempt_reconciliation(uuid,text,text,text)
  to authenticated;


revoke all on function public.create_order_idempotent(jsonb,text)
  from public,anon,service_role;
grant execute on function public.create_order_idempotent(jsonb,text)
  to authenticated;

commit;
),
  order_id uuid references public.orders(id) on delete restrict,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  unique(customer_id,idempotency_key),
  check ((order_id is null and completed_at is null)
      or (order_id is not null and completed_at is not null))
);
alter table public.order_creation_requests enable row level security;
revoke all on public.order_creation_requests from public,anon,authenticated;

create or replace function public.create_order_idempotent(
  p_items jsonb,
  p_idempotency_key text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_hash text;
  v_request_id uuid;
  v_order_id uuid;
  v_existing public.order_creation_requests%rowtype;
begin
  if v_actor is null then raise exception 'Authentication required'; end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array'
     or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20
     or length(trim(coalesce(p_idempotency_key,''))) not between 8 and 200 then
    raise exception 'A valid order item list and idempotency key are required';
  end if;
  v_hash:=md5(p_items::text);

  insert into public.order_creation_requests(customer_id,idempotency_key,payload_hash)
  values(v_actor,trim(p_idempotency_key),v_hash)
  on conflict(customer_id,idempotency_key) do nothing
  returning id into v_request_id;

  if v_request_id is null then
    select * into v_existing from public.order_creation_requests
     where customer_id=v_actor and idempotency_key=trim(p_idempotency_key)
     for update;
    if not found then raise exception 'Order request could not be resolved; retry safely'; end if;
    if v_existing.payload_hash<>v_hash then
      raise exception 'Idempotency key payload mismatch; use a new key for changed cart contents';
    end if;
    if v_existing.order_id is null then
      raise exception 'Order creation is still processing; retry with the same key';
    end if;
    return v_existing.order_id;
  end if;

  v_order_id:=public.create_order(p_items);
  update public.order_creation_requests
     set order_id=v_order_id,completed_at=now()
   where id=v_request_id;
  return v_order_id;
end;
$function$;

revoke all on function public.create_payment_attempt(uuid,uuid,text,text)
  from public,anon,authenticated,service_role;
revoke all on function public.record_payment_attempt_checkout(uuid,text,timestamptz)
  from public,anon,authenticated,service_role;
revoke all on function public.record_payment_provider_event(text,text,uuid,text,text,boolean,boolean,text,bigint,text)
  from public,anon,authenticated,service_role;
revoke all on function public.get_my_order_timeline(uuid)
  from public,anon,service_role;
grant execute on function public.create_payment_attempt(uuid,uuid,text,text) to service_role;
grant execute on function public.record_payment_attempt_checkout(uuid,text,timestamptz) to service_role;
grant execute on function public.record_payment_provider_event(text,text,uuid,text,text,boolean,boolean,text,bigint,text) to service_role;
grant execute on function public.get_my_order_timeline(uuid) to authenticated;


revoke all on function public.get_admin_payment_reconciliation_queue()
  from public,anon,service_role;
revoke all on function public.admin_resolve_payment_attempt_reconciliation(uuid,text,text,text)
  from public,anon,service_role;
grant execute on function public.get_admin_payment_reconciliation_queue()
  to authenticated;
grant execute on function public.admin_resolve_payment_attempt_reconciliation(uuid,text,text,text)
  to authenticated;

commit;
