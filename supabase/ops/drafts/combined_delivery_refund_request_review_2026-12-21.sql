-- COMBINED DELIVERY EVIDENCE + REFUND REQUEST/REVIEW REVIEW DRAFT.
-- DO NOT APPLY TO LIVE. Disposable PostgreSQL review only.
-- Intended order: immutable order delivery snapshot/evidence tables first,
-- then refund tables/RPCs which depend on those objects.
-- Based on primary Live migrations 001-014 (Seller NET + private Storage MIME).
-- Completion is intentionally hard-disabled and has no EXECUTE grant.
-- This artifact does not call a payment provider or move money.
begin;

-- TAKIYAHUB DELIVERY EVIDENCE — REVIEW DRAFT ONLY
-- Branch-only design artifact. NOT a canonical migration. DO NOT APPLY TO LIVE.
-- Preconditions: Marketplace migrations 001-013 are present in a disposable test DB.
-- Purpose: preserve item-time delivery type and record trusted access/service events.
-- Refund and digital file transfer remain disabled. This draft does not issue signed URLs.

-- Existing historical rows cannot safely inherit today's product delivery type:
-- a seller may have edited it since purchase. Mark history unknown and fail closed.
alter table public.order_items
  add column if not exists delivery_type_snapshot text not null default 'unknown'
  check (delivery_type_snapshot in ('digital_file','service','unknown'));

-- Replace checkout creation so each new order item stores the immutable type
-- read from the same published product row used for price/seller snapshots.
create or replace function public.create_order(p_items jsonb)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_customer uuid := auth.uid();
  v_order_id uuid;
  v_role public.account_role;
  v_active boolean;
  v_item record;
  v_subtotal numeric := 0;
  v_line numeric;
begin
  if v_customer is null then raise exception 'Authentication required'; end if;
  select role,is_active into v_role,v_active
    from public.profiles where id=v_customer;
  if not found or v_active is distinct from true or v_role <> 'customer' then
    raise exception 'Active customer account required';
  end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'Order items must be a JSON array';
  end if;
  if jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 20 then
    raise exception 'Order must contain between 1 and 20 items';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
    where x.product_id is null or x.quantity is null or x.quantity < 1 or x.quantity > 20
  ) then raise exception 'Invalid product or quantity'; end if;
  if (select count(*) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer))
     <> (select count(distinct product_id) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)) then
    raise exception 'Duplicate product IDs are not allowed';
  end if;

  for v_item in
    select x.product_id,x.quantity,p.seller_id,p.title,p.price_minor,p.currency,p.delivery_type
    from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
    join public.products p on p.id=x.product_id
    join public.profiles seller_profile
      on seller_profile.id=p.seller_id
     and seller_profile.role='seller'
     and seller_profile.is_active=true
    where p.status='published'
    order by p.id
    for share of p, seller_profile
  loop
    if v_item.seller_id=v_customer then raise exception 'You cannot purchase your own listing'; end if;
    if v_item.currency <> 'BDT' then raise exception 'Unsupported currency'; end if;
    if v_item.delivery_type not in ('digital_file','service') then
      raise exception 'Unsupported delivery type';
    end if;
    v_line := v_item.price_minor::numeric * v_item.quantity;
    if v_line > 9000000000000000 then raise exception 'Order amount exceeds supported limit'; end if;
    v_subtotal := v_subtotal + v_line;
  end loop;

  if (select count(*) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer))
     <> (select count(*) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
         join public.products p on p.id=x.product_id and p.status='published'
         join public.profiles seller_profile on seller_profile.id=p.seller_id
           and seller_profile.role='seller' and seller_profile.is_active=true) then
    raise exception 'One or more products are unavailable';
  end if;
  if v_subtotal <= 0 or v_subtotal > 9000000000000000 then
    raise exception 'Order total must be greater than zero and within supported limit';
  end if;

  insert into public.orders(customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
  values(v_customer,'pending_payment','BDT',v_subtotal::bigint,0,v_subtotal::bigint)
  returning id into v_order_id;

  insert into public.order_items(
    order_id,product_id,seller_id,product_title_snapshot,
    unit_price_minor,quantity,line_total_minor,delivery_type_snapshot
  )
  select v_order_id,p.id,p.seller_id,p.title,p.price_minor,x.quantity,
         (p.price_minor::numeric*x.quantity)::bigint,p.delivery_type
  from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  join public.products p on p.id=x.product_id and p.status='published';

  return v_order_id;
end $$;
revoke all on function public.create_order(jsonb) from public, anon;
grant execute on function public.create_order(jsonb) to authenticated;

-- Freeze all commercial and delivery snapshots after checkout. Historical
-- 'unknown' snapshots remain unknown; never backfill from mutable products.
create or replace function public.guard_order_item_snapshot()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.order_id is distinct from old.order_id
     or new.product_id is distinct from old.product_id
     or new.seller_id is distinct from old.seller_id
     or new.product_title_snapshot is distinct from old.product_title_snapshot
     or new.unit_price_minor is distinct from old.unit_price_minor
     or new.quantity is distinct from old.quantity
     or new.line_total_minor is distinct from old.line_total_minor
     or new.delivery_type_snapshot is distinct from old.delivery_type_snapshot then
    raise exception 'Order item purchase snapshots are immutable';
  end if;
  return new;
end $$;
revoke all on function public.guard_order_item_snapshot() from public,anon,authenticated;
drop trigger if exists guard_order_item_snapshot on public.order_items;
create trigger guard_order_item_snapshot
before update on public.order_items
for each row execute function public.guard_order_item_snapshot();

-- Append-only service fulfilment evidence. No browser can insert or update events.
create table if not exists public.service_delivery_events (
  id uuid primary key default gen_random_uuid(),
  order_item_id uuid not null references public.order_items(id) on delete restrict,
  seller_id uuid not null references public.profiles(id) on delete restrict,
  actor_id uuid not null references public.profiles(id) on delete restrict,
  event_type text not null check (event_type in ('started','completed')),
  evidence_reference text,
  note text not null check (length(trim(note)) between 5 and 500),
  occurred_at timestamptz not null default now(),
  check (evidence_reference is null or length(trim(evidence_reference)) between 8 and 500)
);
create index if not exists service_delivery_events_item_time_idx
  on public.service_delivery_events(order_item_id,occurred_at,id);
create unique index if not exists service_delivery_one_start_uq
  on public.service_delivery_events(order_item_id) where event_type='started';
create unique index if not exists service_delivery_one_complete_uq
  on public.service_delivery_events(order_item_id) where event_type='completed';
alter table public.service_delivery_events enable row level security;
drop policy if exists service_delivery_events_participant_read on public.service_delivery_events;
create policy service_delivery_events_participant_read
  on public.service_delivery_events for select to authenticated
  using (
    public.is_admin()
    or seller_id=(select auth.uid())
    or exists (
      select 1 from public.order_items oi
      join public.orders o on o.id=oi.order_id
      where oi.id=service_delivery_events.order_item_id
        and o.customer_id=(select auth.uid())
    )
  );
revoke all on public.service_delivery_events from public,anon,authenticated;
grant select on public.service_delivery_events to authenticated;

create or replace function public.seller_record_service_event(
  p_order_item_id uuid,
  p_event_type text,
  p_note text,
  p_evidence_reference text default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_item public.order_items%rowtype;
  v_order public.orders%rowtype;
  v_order_id uuid;
  v_event_id uuid;
  v_started boolean;
  v_completed boolean;
begin
  if v_actor is null then raise exception 'Authentication required'; end if;
  if p_event_type not in ('started','completed')
     or length(trim(coalesce(p_note,''))) not between 5 and 500
     or (p_evidence_reference is not null
         and length(trim(p_evidence_reference)) not between 8 and 500) then
    raise exception 'Valid service event details are required';
  end if;

  select order_id into v_order_id from public.order_items where id=p_order_item_id;
  if v_order_id is null then raise exception 'Service order item not found'; end if;
  select * into v_order from public.orders where id=v_order_id for update;
  if not found or v_order.status not in ('paid','processing') then
    raise exception 'Only paid or processing service items can be updated';
  end if;
  select * into v_item from public.order_items
   where id=p_order_item_id and order_id=v_order.id for update;
  if not found or v_item.delivery_type_snapshot<>'service' then
    raise exception 'Service order item not found or delivery type is unknown';
  end if;
  if not public.is_admin() and (
    not exists(select 1 from public.profiles p
      where p.id=v_actor and p.role='seller' and p.is_active=true)
    or v_item.seller_id<>v_actor
  ) then
    raise exception 'Only the assigned active seller or an admin can record fulfilment';
  end if;
  if exists(select 1 from public.refund_requests rr
    where rr.order_id=v_order.id
      and rr.status in ('requested','approved','completed')) then
    raise exception 'Service fulfilment is blocked while a refund is reserved or under review';
  end if;

  select exists(select 1 from public.service_delivery_events
    where order_item_id=v_item.id and event_type='started'),
         exists(select 1 from public.service_delivery_events
    where order_item_id=v_item.id and event_type='completed')
    into v_started,v_completed;

  if p_event_type='started' and v_started then
    raise exception 'Service has already been started';
  end if;
  if p_event_type='completed' and (not v_started or v_completed) then
    raise exception 'Service must be started and not already completed';
  end if;

  insert into public.service_delivery_events(
    order_item_id,seller_id,actor_id,event_type,evidence_reference,note
  ) values(
    v_item.id,v_item.seller_id,v_actor,p_event_type,
    nullif(trim(p_evidence_reference),''),trim(p_note)
  ) returning id into v_event_id;
  return v_event_id;
end $$;
revoke all on function public.seller_record_service_event(uuid,text,text,text)
  from public,anon,authenticated;
grant execute on function public.seller_record_service_event(uuid,text,text,text)
  to authenticated;

-- Record a digital access grant only from the trusted backend, AFTER the server
-- successfully creates the short-lived signed URL and BEFORE returning it to the
-- customer. If this insert fails, the backend MUST NOT return the signed URL.
-- A successful grant is conservatively treated as a download for refund eligibility.
create table if not exists public.digital_access_grants (
  id uuid primary key default gen_random_uuid(),
  order_item_id uuid not null references public.order_items(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  product_id uuid not null references public.products(id) on delete restrict,
  file_object_path text not null,
  file_version_fingerprint text not null,
  granted_at timestamptz not null default now(),
  backend_request_id text not null unique
    check (length(trim(backend_request_id)) between 8 and 200)
);
create index if not exists digital_access_grants_item_time_idx
  on public.digital_access_grants(order_item_id,granted_at);
alter table public.digital_access_grants enable row level security;
drop policy if exists digital_access_grants_owner_seller_admin_read on public.digital_access_grants;
create policy digital_access_grants_owner_seller_admin_read
  on public.digital_access_grants for select to authenticated
  using (
    public.is_admin()
    or customer_id=(select auth.uid())
    or exists(select 1 from public.order_items oi
      where oi.id=digital_access_grants.order_item_id
        and oi.seller_id=(select auth.uid()))
  );
revoke all on public.digital_access_grants from public,anon,authenticated;
grant select on public.digital_access_grants to authenticated;

create or replace function public.record_digital_access_grant(
  p_order_item_id uuid,
  p_backend_request_id text,
  p_file_version_fingerprint text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.order_items%rowtype;
  v_order public.orders%rowtype;
  v_order_id uuid;
  v_file public.product_files%rowtype;
  v_id uuid;
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted backend role required';
  end if;
  if length(trim(coalesce(p_backend_request_id,''))) not between 8 and 200
     or length(trim(coalesce(p_file_version_fingerprint,''))) not between 8 and 200 then
    raise exception 'Trusted request and file version fingerprints are required';
  end if;

  select order_id into v_order_id from public.order_items where id=p_order_item_id;
  if v_order_id is null then raise exception 'Digital order item not found'; end if;
  select * into v_order from public.orders where id=v_order_id for update;
  if not found or v_order.status not in ('paid','processing','completed') then
    raise exception 'Paid digital order is required';
  end if;
  select * into v_item from public.order_items
   where id=p_order_item_id and order_id=v_order.id for update;
  if not found or v_item.delivery_type_snapshot<>'digital_file' then
    raise exception 'Digital order item not found or delivery type is unknown';
  end if;
  if not exists(select 1 from public.payment_records pr
    where pr.order_id=v_order.id and pr.status='verified'
      and pr.amount_minor=v_order.total_minor and pr.currency=v_order.currency) then
    raise exception 'Verified payment required';
  end if;
  if exists(select 1 from public.refund_requests rr
    where rr.order_id=v_order.id
      and rr.status in ('requested','approved','completed')) then
    raise exception 'Digital access is blocked while a refund is reserved or under review';
  end if;
  select * into v_file from public.product_files
   where product_id=v_item.product_id;
  if not found or v_file.bucket_id<>'takiya-product-files' then
    raise exception 'Private digital product file is unavailable';
  end if;

  insert into public.digital_access_grants(
    order_item_id,customer_id,product_id,file_object_path,
    file_version_fingerprint,backend_request_id
  ) values(
    v_item.id,v_order.customer_id,v_item.product_id,v_file.object_path,
    trim(p_file_version_fingerprint),trim(p_backend_request_id)
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.record_digital_access_grant(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.record_digital_access_grant(uuid,text,text)
  to service_role;
-- Integration contract (not implemented here):
-- 1) Server authenticates customer JWT and resolves owned paid order item.
-- 2) Server creates short-lived signed URL from private bucket.
-- 3) Server calls record_digital_access_grant using service_role.
-- 4) Server returns URL only if step 3 succeeds; otherwise discards URL.
-- 5) Never expose service_role or allow browser invocation of the RPC.
-- 6) Refund request/review RPC must lock payment -> order -> item and reject
--    ordinary eligibility if any digital_access_grants row exists, or if a
--    service started/completed event exists. Historical 'unknown' fails closed.

-- MAIN-SCHEMA REFUND LIFECYCLE — REVIEW DRAFT ONLY.
-- Target: canonical Marketplace schema after migrations 001–013.
-- Do not apply to Live. This file is intentionally under ops/drafts, not migrations.
-- Preconditions: migration 013 Seller NET accounting is applied in the target test schema;
-- current owner-approved 0%% policy requires total Seller NET == captured BDT gross.
-- No provider API is called: completion records an externally executed refund only.

create table if not exists public.refund_requests (
  id uuid primary key default gen_random_uuid(),
  payment_record_id uuid not null references public.payment_records(id) on delete restrict,
  order_id uuid not null references public.orders(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  amount_minor bigint not null check (amount_minor > 0),
  status text not null default 'requested'
    check (status in ('requested','approved','rejected','completed')),
  review_class text not null default 'standard'
    check (review_class in ('standard','exception_review')),
  eligibility_checked_at timestamptz not null default now(),
  customer_reason text not null check (length(trim(customer_reason)) between 5 and 500),
  review_reason text,
  completion_reason text,
  approved_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  completed_by uuid references public.profiles(id),
  completed_at timestamptz,
  provider_reference text,
  proof_reference text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (review_reason is null or length(trim(review_reason)) between 5 and 500),
  check (completion_reason is null or length(trim(completion_reason)) between 5 and 500),
  check (provider_reference is null or length(trim(provider_reference)) between 4 and 200),
  check (proof_reference is null or length(trim(proof_reference)) between 8 and 500)
);

alter table public.refund_requests
  add column if not exists review_class text not null default 'standard';
alter table public.refund_requests
  add column if not exists eligibility_checked_at timestamptz not null default now();
do $$ begin
  if not exists(select 1 from pg_constraint where conname='refund_requests_review_class_check'
    and conrelid='public.refund_requests'::regclass) then
    alter table public.refund_requests add constraint refund_requests_review_class_check
      check (review_class in ('standard','exception_review'));
  end if;
end $$;

create unique index if not exists refund_requests_provider_reference_uq
  on public.refund_requests(provider_reference)
  where provider_reference is not null;
create index if not exists refund_requests_customer_created_idx
  on public.refund_requests(customer_id, created_at desc);
create index if not exists refund_requests_payment_status_idx
  on public.refund_requests(payment_record_id, status);

create table if not exists public.refund_events (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null references public.refund_requests(id) on delete restrict,
  actor_id uuid references public.profiles(id),
  event_type text not null check (event_type in ('requested','approved','rejected','completed')),
  details jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);
create index if not exists refund_events_request_time_idx
  on public.refund_events(refund_request_id, occurred_at);

create table if not exists public.refund_seller_adjustments (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null references public.refund_requests(id) on delete restrict,
  seller_id uuid not null references public.profiles(id) on delete restrict,
  amount_minor bigint not null check (amount_minor > 0),
  created_at timestamptz not null default now(),
  unique(refund_request_id, seller_id)
);
create index if not exists refund_seller_adjustments_seller_idx
  on public.refund_seller_adjustments(seller_id, refund_request_id);

alter table public.refund_requests enable row level security;
alter table public.refund_events enable row level security;
alter table public.refund_seller_adjustments enable row level security;

drop policy if exists refund_requests_owner_admin_read on public.refund_requests;
create policy refund_requests_owner_admin_read on public.refund_requests
  for select to authenticated
  using (customer_id=(select auth.uid()) or public.is_admin());

drop policy if exists refund_events_owner_admin_read on public.refund_events;
create policy refund_events_owner_admin_read on public.refund_events
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.refund_requests r
       where r.id=refund_events.refund_request_id
         and r.customer_id=(select auth.uid())
    )
  );

drop policy if exists refund_seller_adjustments_admin_read on public.refund_seller_adjustments;
create policy refund_seller_adjustments_admin_read on public.refund_seller_adjustments
  for select to authenticated using (public.is_admin());

revoke all on public.refund_requests, public.refund_events,
  public.refund_seller_adjustments from anon, authenticated;
grant select on public.refund_requests, public.refund_events,
  public.refund_seller_adjustments to authenticated;

create or replace function public.request_order_refund(
  p_payment_record_id uuid,
  p_amount_minor bigint,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
  v_reserved bigint;
  v_item_count integer;
  v_unknown_count integer;
  v_exception_count integer;
  v_review_class text;
  v_refund_id uuid;
begin
  if v_actor is null then raise exception 'Authentication required'; end if;
  if p_amount_minor is null or p_amount_minor<=0
     or length(trim(coalesce(p_reason,'')))<5
     or length(trim(coalesce(p_reason,'')))>500 then
    raise exception 'A positive refund amount and reason of 5–500 characters are required';
  end if;

  select * into v_payment from public.payment_records
   where id=p_payment_record_id for update;
  if not found or v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Only a verified, not-fully-refunded payment can be refunded';
  end if;

  select * into v_order from public.orders
   where id=v_payment.order_id for update;
  if not found or v_order.customer_id<>v_actor then
    raise exception 'Refund payment does not belong to the signed-in customer';
  end if;

  if not exists (
    select 1 from public.profiles p
     where p.id=v_actor and p.role='customer' and p.is_active=true
  ) then
    raise exception 'Active customer account required';
  end if;

  if v_order.status not in ('paid','processing','completed') then
    raise exception 'Only paid, processing or completed orders can be considered for refund';
  end if;

  -- Lock order items after payment and order rows. This serializes refund requests
  -- against service events and trusted digital-access grants.
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  select count(*)::integer,
         count(*) filter (where oi.delivery_type_snapshot='unknown')::integer,
         count(*) filter (where
           exists(select 1 from public.digital_access_grants dag
                   where dag.order_item_id=oi.id)
           or exists(select 1 from public.service_delivery_events sde
                      where sde.order_item_id=oi.id
                        and sde.event_type in ('started','completed'))
           or (oi.delivery_type_snapshot='service' and v_order.status='completed'))::integer
    into v_item_count,v_unknown_count,v_exception_count
    from public.order_items oi where oi.order_id=v_order.id;

  if v_item_count=0 or v_unknown_count>0 then
    raise exception 'Refund eligibility is unavailable for empty or legacy unknown-delivery orders';
  end if;

  if v_exception_count>0 and v_exception_count<v_item_count then
    raise exception 'Mixed eligible and delivered items require item-level refund allocation; request blocked';
  end if;

  if v_exception_count=v_item_count then
    v_review_class:='exception_review';
  else
    v_review_class:='standard';
    if v_order.created_at>now()
       or (now() at time zone 'Asia/Dhaka')>
         ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days') then
      raise exception 'Standard refund requests must be submitted within 7 days of order creation';
    end if;
  end if;

  select coalesce(sum(amount_minor),0)::bigint into v_reserved
    from public.refund_requests
   where payment_record_id=v_payment.id
     and status in ('requested','approved','completed');

  if v_reserved+p_amount_minor>v_payment.amount_minor then
    raise exception 'Requested, approved and completed refunds cannot exceed captured payment';
  end if;

  insert into public.refund_requests(
    payment_record_id,order_id,customer_id,amount_minor,customer_reason,
    review_class,eligibility_checked_at
  ) values (
    v_payment.id,v_order.id,v_actor,p_amount_minor,trim(p_reason),
    v_review_class,now()
  ) returning id into v_refund_id;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund_id,v_actor,'requested',
    jsonb_build_object('amount_minor',p_amount_minor,'reason',trim(p_reason),'review_class',v_review_class));

  return v_refund_id;
end;
$function$;

create or replace function public.admin_review_order_refund(
  p_refund_request_id uuid,
  p_decision text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_refund public.refund_requests%rowtype;
  v_actor uuid := auth.uid();
  v_payment_id uuid;
  v_order_id uuid;
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if p_decision is null or p_decision not in ('approved','rejected')
     or length(trim(coalesce(p_reason,'')))<5
     or length(trim(coalesce(p_reason,'')))>500 then
    raise exception 'Valid refund decision and review reason are required';
  end if;

  select payment_record_id,order_id into v_payment_id,v_order_id
    from public.refund_requests where id=p_refund_request_id;
  if v_payment_id is null or v_order_id is null then
    raise exception 'Refund request not found';
  end if;
  select * into v_payment from public.payment_records
   where id=v_payment_id for update;
  if not found or v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Refund payment is no longer eligible for review';
  end if;
  select * into v_order from public.orders where id=v_order_id for update;
  if not found then raise exception 'Refund order is missing'; end if;
  if v_payment.order_id<>v_order.id then
    raise exception 'Refund payment/order linkage is inconsistent';
  end if;
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  select * into v_refund from public.refund_requests
   where id=p_refund_request_id for update;
  if not found or v_refund.status<>'requested' then
    raise exception 'Refund request is not awaiting review';
  end if;
  if v_refund.payment_record_id<>v_payment.id
     or v_refund.order_id<>v_order.id
     or v_refund.customer_id<>v_order.customer_id then
    raise exception 'Refund payment/order/customer linkage is inconsistent';
  end if;
  if not exists(select 1 from public.refund_request_items rri
    where rri.refund_request_id=v_refund.id)
     or (select coalesce(sum(rri.amount_minor),0)
           from public.refund_request_items rri
          where rri.refund_request_id=v_refund.id)<>v_refund.amount_minor
     or exists(select 1 from public.refund_request_items rri
       join public.order_items oi on oi.id=rri.order_item_id
       where rri.refund_request_id=v_refund.id
         and (oi.order_id<>v_order.id or oi.seller_id<>rri.seller_id
           or oi.delivery_type_snapshot='unknown')) then
    raise exception 'Refund item allocations are missing or inconsistent';
  end if;
  if v_refund.review_class='standard' then
    if (v_refund.eligibility_checked_at at time zone 'Asia/Dhaka')>
       ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days')
       or exists(select 1 from public.refund_request_items rri
          join public.digital_access_grants dag on dag.order_item_id=rri.order_item_id
         where rri.refund_request_id=v_refund.id)
       or exists(select 1 from public.refund_request_items rri
          join public.service_delivery_events sde on sde.order_item_id=rri.order_item_id
         where rri.refund_request_id=v_refund.id
           and sde.event_type in ('started','completed'))
       or (v_order.status='completed' and exists(
          select 1 from public.refund_request_items rri
          join public.order_items oi on oi.id=rri.order_item_id
          where rri.refund_request_id=v_refund.id
            and oi.delivery_type_snapshot='service')) then
      raise exception 'Allocated item standard eligibility changed; Admin review blocked';
    end if;
  end if;

  update public.refund_requests
     set status=p_decision,
         review_reason=trim(p_reason),
         approved_by=case when p_decision='approved' then v_actor else null end,
         reviewed_at=now(),
         updated_at=now()
   where id=v_refund.id;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund.id,v_actor,p_decision,
    jsonb_build_object('reason',trim(p_reason),'review_class',v_refund.review_class));
end;
$function$;
create or replace function public.admin_complete_order_refund(
  p_refund_request_id uuid,
  p_provider_reference text,
  p_proof_reference text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_payment_id uuid;
  v_order_id uuid;
  v_refund public.refund_requests%rowtype;
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
  v_payment_tx uuid;
  v_refund_tx uuid;
  v_cash uuid;
  v_cumulative_before bigint;
  v_cumulative_after bigint;
  v_original_seller_total bigint;
  v_prior_adjustment_total bigint;
  v_delta_total bigint := 0;
  v_seller record;
  v_prior_seller_adjusted bigint;
  v_seller_delta bigint;
begin
  raise exception 'Refund completion is disabled until a verified provider execution workflow is independently released';
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if length(trim(coalesce(p_provider_reference,'')))<4
     or length(trim(coalesce(p_provider_reference,'')))>200
     or length(trim(coalesce(p_proof_reference,'')))<8
     or length(trim(coalesce(p_proof_reference,'')))>500
     or length(trim(coalesce(p_reason,'')))<5
     or length(trim(coalesce(p_reason,'')))>500 then
    raise exception 'Provider refund reference, proof reference and reason are required';
  end if;

  -- Lock order: payment row, order row, order items by UUID, then refund row.
  select payment_record_id,order_id into v_payment_id,v_order_id
    from public.refund_requests where id=p_refund_request_id;
  if v_payment_id is null or v_order_id is null then
    raise exception 'Refund request not found';
  end if;

  select * into v_payment from public.payment_records
   where id=v_payment_id for update;
  if not found then raise exception 'Original payment record is missing'; end if;
  if v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Payment is not refundable or has already been fully refunded';
  end if;

  select * into v_order from public.orders
   where id=v_order_id for update;
  if not found then raise exception 'Refund order is missing'; end if;
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  select * into v_refund from public.refund_requests
   where id=p_refund_request_id for update;
  if not found or v_refund.status<>'approved' then
    raise exception 'Only an approved refund can be completed';
  end if;
  if v_refund.approved_by is null then
    raise exception 'Refund approval attribution is missing';
  end if;
  if v_refund.approved_by=v_actor then
    raise exception 'A different administrator must confirm refund completion';
  end if;

  if v_order.id<>v_refund.order_id or v_order.customer_id<>v_refund.customer_id then
    raise exception 'Refund order/customer ownership is inconsistent';
  end if;
  if v_refund.review_class='standard' then
    if (v_refund.eligibility_checked_at at time zone 'Asia/Dhaka')>
       ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days')
       or exists(select 1 from public.digital_access_grants dag
          join public.order_items oi on oi.id=dag.order_item_id
         where oi.order_id=v_order.id)
       or exists(select 1 from public.service_delivery_events sde
          join public.order_items oi on oi.id=sde.order_item_id
         where oi.order_id=v_order.id
           and sde.event_type in ('started','completed'))
       or (v_order.status='completed' and exists(
          select 1 from public.order_items oi
           where oi.order_id=v_order.id and oi.delivery_type_snapshot='service')) then
      raise exception 'Standard refund eligibility changed; completion blocked for special review';
    end if;
  end if;
  if v_payment.order_id<>v_order.id or v_payment.amount_minor<=0
     or v_payment.currency<>'BDT' then
    raise exception 'Original payment does not match the refund order contract';
  end if;
  if v_order.currency<>'BDT' or v_order.total_minor<>v_payment.amount_minor
     or v_order.subtotal_minor<>v_payment.amount_minor
     or v_order.commission_minor<>0 then
    raise exception 'Refund is blocked: original order does not satisfy approved 0%% Seller NET accounting';
  end if;

  select coalesce(sum(amount_minor),0)::bigint into v_cumulative_before
    from public.refund_requests
   where payment_record_id=v_payment.id
     and status='completed'
     and id<>v_refund.id;
  v_cumulative_after:=v_cumulative_before+v_refund.amount_minor;
  if v_refund.amount_minor<=0 or v_cumulative_after>v_payment.amount_minor then
    raise exception 'Cumulative completed refunds cannot exceed captured gross';
  end if;

  select id into v_payment_tx from public.ledger_transactions
   where reference_type='order_payment' and reference_id=v_order.id;
  if v_payment_tx is null then raise exception 'Original payment journal is missing'; end if;

  select id into v_cash from public.ledger_accounts
   where code='1000' and account_type='asset' and currency='BDT' and is_active;
  if v_cash is null or
     (select count(*) from public.ledger_accounts
       where code='1000' and account_type='asset' and currency='BDT' and is_active)<>1 then
    raise exception 'Exactly one active BDT cash-clearing asset account is required';
  end if;

  if (select coalesce(sum(debit_minor),0)
        from public.ledger_entries
       where transaction_id=v_payment_tx and account_id=v_cash)<>v_payment.amount_minor
     or not public.ledger_transaction_is_balanced(v_payment_tx) then
    raise exception 'Original payment journal does not reconcile to captured gross';
  end if;

  select coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint
    into v_original_seller_total
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where e.transaction_id=v_payment_tx
     and a.seller_id is not null
     and a.account_type='liability'
     and a.currency='BDT';
  if v_original_seller_total<>v_payment.amount_minor then
    raise exception 'Original Seller Payable credits do not equal captured gross under 0%% policy';
  end if;

  if exists (
    select 1 from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
    where e.transaction_id=v_payment_tx
      and a.code in ('2200','4000')
      and e.credit_minor>0
  ) then
    raise exception 'Original payment journal contains a retained residual or Marketplace income contrary to 0%% policy';
  end if;

  select coalesce(sum(a.amount_minor),0)::bigint into v_prior_adjustment_total
    from public.refund_seller_adjustments a
    join public.refund_requests r on r.id=a.refund_request_id
   where r.payment_record_id=v_payment.id;
  if v_prior_adjustment_total<>v_cumulative_before then
    raise exception 'Prior Seller NET refund adjustments do not reconcile to completed refund total';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values('order_refund',v_refund.id,
    'Externally confirmed customer refund; proportional Seller NET reversal',v_actor)
  returning id into v_refund_tx;

  -- Recompute the cumulative target across all sellers, using Largest Remainder
  -- so the per-seller targets sum exactly to cumulative refunded paisa.
  for v_seller in
    with original_seller_net as (
      select a.seller_id,a.id as account_id,
             sum(e.credit_minor-e.debit_minor)::bigint as original_net
        from public.ledger_entries e
        join public.ledger_accounts a on a.id=e.account_id
       where e.transaction_id=v_payment_tx
         and a.seller_id is not null
         and a.account_type='liability'
         and a.currency='BDT'
       group by a.seller_id,a.id
    ),
    base_targets as (
      select seller_id,account_id,original_net,
             floor(v_cumulative_after::numeric*original_net/v_payment.amount_minor)::bigint as base_target,
             mod(v_cumulative_after::numeric*original_net,v_payment.amount_minor::numeric) as remainder_value
        from original_seller_net
    ),
    ranked_targets as (
      select seller_id,account_id,original_net,base_target,
             (v_cumulative_after-sum(base_target) over ()) as remaining_units,
             row_number() over (order by remainder_value desc,seller_id) as remainder_rank
        from base_targets
    )
    select seller_id,account_id,
           base_target + case when remainder_rank<=remaining_units then 1 else 0 end as cumulative_target
      from ranked_targets
     order by seller_id
  loop
    select coalesce(sum(a.amount_minor),0)::bigint into v_prior_seller_adjusted
      from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
     where r.payment_record_id=v_payment.id and a.seller_id=v_seller.seller_id;

    v_seller_delta:=v_seller.cumulative_target-v_prior_seller_adjusted;
    if v_seller_delta<0 then
      raise exception 'Cumulative Seller NET refund target moved backwards';
    end if;

    if v_seller_delta>0 then
      insert into public.refund_seller_adjustments(
        refund_request_id,seller_id,amount_minor
      ) values(v_refund.id,v_seller.seller_id,v_seller_delta);

      insert into public.ledger_entries(
        transaction_id,account_id,debit_minor,credit_minor
      ) values(v_refund_tx,v_seller.account_id,v_seller_delta,0);

      v_delta_total:=v_delta_total+v_seller_delta;
    end if;
  end loop;

  if v_delta_total<>v_refund.amount_minor then
    raise exception 'Seller NET reversal delta does not equal refund gross';
  end if;

  insert into public.ledger_entries(
    transaction_id,account_id,debit_minor,credit_minor
  ) values(v_refund_tx,v_cash,0,v_refund.amount_minor);

  if not public.ledger_transaction_is_balanced(v_refund_tx) then
    raise exception 'Refund reversal journal is not balanced';
  end if;

  update public.refund_requests
     set status='completed',
         completion_reason=trim(p_reason),
         provider_reference=trim(p_provider_reference),
         proof_reference=trim(p_proof_reference),
         completed_by=v_actor,
         completed_at=now(),
         updated_at=now()
   where id=v_refund.id;

  update public.payment_records
     set status=case when v_cumulative_after=v_payment.amount_minor
                     then 'refunded' else 'partially_refunded' end
   where id=v_payment.id;

  if v_cumulative_after=v_payment.amount_minor then
    update public.orders set status='refunded',updated_at=now()
     where id=v_order.id;
  end if;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund.id,v_actor,'completed',
    jsonb_build_object(
      'provider_reference',trim(p_provider_reference),
      'proof_reference',trim(p_proof_reference),
      'reason',trim(p_reason),
      'seller_net_reversal_minor',v_delta_total,
      'cumulative_refunds_minor',v_cumulative_after
    ));
end;
$function$;

revoke all on function public.request_order_refund(uuid,bigint,text)
  from public,anon,authenticated;
grant execute on function public.request_order_refund(uuid,bigint,text)
  to authenticated;
revoke all on function public.admin_review_order_refund(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.admin_review_order_refund(uuid,text,text)
  to authenticated;
revoke all on function public.admin_complete_order_refund(uuid,text,text,text)
  from public,anon,authenticated;
-- Intentionally no EXECUTE grant for admin_complete_order_refund. The function body also fails closed.

commit;
