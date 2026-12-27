-- TakiyaHub combined delivery + item-level refund schema candidate.
-- Draft only: do not apply to production until independent review, backup/restore,
-- and controlled live release approval are complete.
-- This candidate preserves fail-closed behavior: refund completion remains disabled;
-- no payment provider is called and no money is moved. Digital Storage transfer remains disabled.
-- Derived from reviewed branch drafts; the individual sources remain in ops/drafts.

begin;

-- Immutable per-item Seller NET snapshot for item-level refund accounting.
-- Under the currently approved 0% commission policy each new item Seller NET
-- equals its immutable line gross. Only historical paid orders whose captured
-- total exactly reconciles to their item lines are safely backfilled; all other
-- historical rows remain NULL and the refund calculator fails closed.
alter table public.order_items
  add column if not exists seller_net_minor bigint;
do $seller_net_constraint$
begin
  if not exists (
    select 1 from pg_constraint
     where conname='order_items_seller_net_minor_check'
       and conrelid='public.order_items'::regclass
  ) then
    alter table public.order_items
      add constraint order_items_seller_net_minor_check
      check (seller_net_minor is null or
             (seller_net_minor>=0 and seller_net_minor<=line_total_minor));
  end if;
end;
$seller_net_constraint$;

do $seller_net_snapshot$
begin
  if exists(select 1 from public.order_items oi
    where oi.seller_net_minor is not null
      and (oi.seller_net_minor<0 or oi.seller_net_minor>oi.line_total_minor)) then
    raise exception 'Existing item Seller NET snapshots are outside their immutable line gross';
  end if;
  update public.order_items oi
     set seller_net_minor=oi.line_total_minor
    from public.orders o
   where o.id=oi.order_id
     and oi.seller_net_minor is null
     and o.status in ('paid','processing','completed')
     and o.currency='BDT'
     and o.commission_minor=o.total_minor
     and o.total_minor=o.subtotal_minor
     and (select coalesce(sum(x.line_total_minor),0)
            from public.order_items x where x.order_id=o.id)=o.total_minor;
end;
$seller_net_snapshot$;

-- COMBINED DELIVERY EVIDENCE + REFUND REQUEST/REVIEW REVIEW DRAFT.
-- DO NOT APPLY TO LIVE. Disposable PostgreSQL review only.
-- Intended order: immutable order delivery snapshot/evidence tables first,
-- then refund tables/RPCs which depend on those objects.
-- Based on primary Live migrations 001-014 (Seller NET + private Storage MIME).
-- Item-level completion logic is draft-only; API EXECUTE remains revoked.
-- This artifact does not call a payment provider or move money.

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
    unit_price_minor,quantity,line_total_minor,delivery_type_snapshot,seller_net_minor
  )
  select v_order_id,p.id,p.seller_id,p.title,p.price_minor,x.quantity,
         (p.price_minor::numeric*x.quantity)::bigint,p.delivery_type,
         (p.price_minor::numeric*x.quantity)::bigint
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
     or new.delivery_type_snapshot is distinct from old.delivery_type_snapshot
     or new.seller_net_minor is distinct from old.seller_net_minor then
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
  if p_event_type is null or p_event_type not in ('started','completed')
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
  if exists(select 1 from public.refund_request_items rri
    join public.refund_requests rr on rr.id=rri.refund_request_id
    where rri.order_item_id=v_item.id and rr.order_id=v_order.id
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
    where pr.order_id=v_order.id and pr.status in ('verified','partially_refunded')
      and pr.amount_minor=v_order.total_minor and pr.currency=v_order.currency) then
    raise exception 'Verified payment required';
  end if;
  if exists(
    select 1
    from public.refund_request_items rri
    join public.refund_requests rr on rr.id=rri.refund_request_id
    where rri.order_item_id=v_item.id
      and rr.order_id=v_order.id
      and rr.status in ('requested','approved','completed')
  ) then
    raise exception 'Digital access is blocked while this item refund is reserved or under review';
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
do $refund_review_class$
begin
  if not exists(select 1 from pg_constraint where conname='refund_requests_review_class_check'
    and conrelid='public.refund_requests'::regclass) then
    alter table public.refund_requests add constraint refund_requests_review_class_check
      check (review_class in ('standard','exception_review'));
  end if;
end $refund_review_class$;

-- Keep lifecycle attribution internally consistent even if a future trusted
-- worker is changed incorrectly. Completion metadata is mandatory only for
-- completed rows; approval/rejection must retain reviewer attribution.
do $refund_lifecycle_metadata$
begin
  if not exists(select 1 from pg_constraint
    where conname='refund_requests_review_metadata_check'
      and conrelid='public.refund_requests'::regclass) then
    alter table public.refund_requests
      add constraint refund_requests_review_metadata_check check (
        status not in ('approved','rejected')
        or (
          reviewed_at is not null
          and review_reason is not null
          and (
            (status='approved' and approved_by is not null)
            or (status='rejected' and approved_by is null)
          )
        )
      );
  end if;
  if not exists(select 1 from pg_constraint
    where conname='refund_requests_completion_metadata_check'
      and conrelid='public.refund_requests'::regclass) then
    alter table public.refund_requests
      add constraint refund_requests_completion_metadata_check check (
        status<>'completed'
        or (
          approved_by is not null
          and reviewed_at is not null
          and completed_by is not null
          and completed_at is not null
          and completion_reason is not null
          and provider_reference is not null
          and proof_reference is not null
        )
      );
  end if;
end $refund_lifecycle_metadata$;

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
  if (select count(*) from public.refund_request_items rri
       where rri.refund_request_id=v_refund.id)<>1
     or (select coalesce(sum(rri.amount_minor),0)
           from public.refund_request_items rri
          where rri.refund_request_id=v_refund.id)<>v_refund.amount_minor
     or exists(select 1 from public.refund_request_items rri
       left join public.order_items oi on oi.id=rri.order_item_id
       where rri.refund_request_id=v_refund.id
         and (oi.id is null or oi.order_id<>v_order.id
           or oi.seller_id<>rri.seller_id
           or oi.delivery_type_snapshot<>rri.delivery_type_snapshot
           or oi.delivery_type_snapshot='unknown'
           or rri.eligibility_class<>v_refund.review_class)) then
    raise exception 'Refund item allocations are missing or inconsistent';
  end if;
  -- Digital-file requests must meet the seven-day filing deadline even
  -- when access/delivery evidence routes them to exception review.
  if exists(
    select 1 from public.refund_request_items rri
    join public.order_items oi on oi.id=rri.order_item_id
    where rri.refund_request_id=v_refund.id
      and oi.delivery_type_snapshot='digital_file'
  ) and (
    v_refund.eligibility_checked_at is null
    or (v_refund.eligibility_checked_at at time zone 'Asia/Dhaka')>
       ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days')
  ) then
    raise exception 'Digital product refund request was filed after the seven-day deadline';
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
-- Internal calculation only: under the currently approved 0% commission
-- contract, allocated item gross equals the Seller NET reversal for this request.
-- This helper posts no journal and is not executable by API roles.
create or replace function public.calculate_refund_item_seller_net_deltas(
  p_refund_request_id uuid
) returns table(seller_id uuid,seller_net_reversal_minor bigint)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_refund public.refund_requests%rowtype;
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
  v_allocated_total bigint;
  v_allocation_count integer;
  v_item_id uuid;
  v_seller_id uuid;
  v_item_seller_net bigint;
  v_line_total bigint;
  v_prior_refunded bigint;
  v_prior_reversed bigint;
  v_cumulative_target bigint;
  v_current_delta bigint;
begin
  select * into v_refund from public.refund_requests
   where id=p_refund_request_id;
  if not found then raise exception 'Refund request not found'; end if;

  select * into v_payment from public.payment_records
   where id=v_refund.payment_record_id;
  if not found then raise exception 'Refund payment is missing'; end if;
  select * into v_order from public.orders where id=v_refund.order_id;
  if not found or v_payment.order_id<>v_order.id
     or v_refund.customer_id<>v_order.customer_id then
    raise exception 'Refund payment/order/customer linkage is inconsistent';
  end if;

  select count(*)::integer,coalesce(sum(rri.amount_minor),0)::bigint
    into v_allocation_count,v_allocated_total
    from public.refund_request_items rri
   where rri.refund_request_id=v_refund.id;
  if v_allocation_count<>1 or v_allocated_total<>v_refund.amount_minor then
    raise exception 'Item allocations must exactly equal the refund request amount';
  end if;

  if exists(
    select 1 from public.refund_request_items rri
    left join public.order_items oi on oi.id=rri.order_item_id
    where rri.refund_request_id=v_refund.id
      and (oi.id is null or oi.order_id<>v_order.id
        or oi.seller_id<>rri.seller_id or rri.amount_minor<=0
        or rri.amount_minor>oi.line_total_minor
        or oi.seller_net_minor is null
        or oi.line_total_minor<=0
        or oi.delivery_type_snapshot is distinct from rri.delivery_type_snapshot
        or rri.delivery_type_snapshot='unknown'
        or rri.eligibility_class is distinct from v_refund.review_class)
  ) then
    raise exception 'Refund item seller/order, Seller NET, delivery snapshot, or eligibility linkage is inconsistent';
  end if;

  -- There is exactly one item per request. Calculate the new delta from
  -- the cumulative completed refunds for that item, not by rounding each
  -- partial request independently. This prevents repeated rounding drift.
  select rri.order_item_id,rri.seller_id,oi.seller_net_minor,
         oi.line_total_minor,rri.amount_minor
    into v_item_id,v_seller_id,v_item_seller_net,v_line_total,v_current_delta
    from public.refund_request_items rri
    join public.order_items oi on oi.id=rri.order_item_id
   where rri.refund_request_id=v_refund.id;

  select coalesce(sum(pri.amount_minor),0)::bigint
    into v_prior_refunded
    from public.refund_request_items pri
    join public.refund_requests prr on prr.id=pri.refund_request_id
   where pri.order_item_id=v_item_id
     and prr.status='completed'
     and prr.id<>v_refund.id;

  select coalesce(sum(rsa.amount_minor),0)::bigint
    into v_prior_reversed
    from public.refund_seller_adjustments rsa
    join public.refund_requests prr on prr.id=rsa.refund_request_id
    join public.refund_request_items pri on pri.refund_request_id=prr.id
   where pri.order_item_id=v_item_id
     and rsa.seller_id=v_seller_id
     and prr.status='completed'
     and prr.id<>v_refund.id;

  if v_prior_refunded<0 or v_prior_refunded+v_current_delta>v_line_total then
    raise exception 'Cumulative completed and current item refunds exceed the item line total';
  end if;

  -- Prior completed reversals must reconcile to the cumulative nearest-paisa
  -- target. A missing or inconsistent historical adjustment blocks completion.
  if v_prior_reversed<>round(
       v_item_seller_net::numeric*v_prior_refunded::numeric
       /v_line_total::numeric)::bigint then
    raise exception 'Prior completed Seller NET adjustments do not reconcile to cumulative nearest-paisa rounding';
  end if;

  v_cumulative_target:=round(
    v_item_seller_net::numeric*(v_prior_refunded+v_current_delta)::numeric
    /v_line_total::numeric
  )::bigint;
  v_current_delta:=v_cumulative_target-v_prior_reversed;
  if v_current_delta<0 then
    raise exception 'Cumulative Seller NET reversal would become negative';
  end if;

  return query select v_seller_id,v_current_delta;
end;
$function$;
revoke all on function public.calculate_refund_item_seller_net_deltas(uuid)
  from public,anon,authenticated,service_role;



revoke all on function public.request_order_refund(uuid,bigint,text)
  from public,anon,authenticated;
-- Legacy amount-only refund RPC intentionally remains ungranted.
revoke all on function public.admin_review_order_refund(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.admin_review_order_refund(uuid,text,text)
  to authenticated;
-- No EXECUTE grant for admin_complete_order_refund; the draft function makes no provider call.

-- ============================================================
-- NEXT REVIEWED COMPONENT
-- ============================================================

-- ITEM-LEVEL REFUND ALLOCATION — REVIEW DRAFT ONLY.
-- Apply only after the combined delivery/refund draft creates refund_requests.
-- DO NOT APPLY TO LIVE. This schema alone does not enable refund requests,
-- Admin approval/completion, provider execution, or money movement.
--
-- Contract:
-- * Every refund request records exactly one positive allocation to one immutable
--   order_items. Seller ownership is copied from order_items, never caller input.
-- * The request RPC must lock payment -> order -> ALL order_items in UUID order
--   before validating/inserting allocations.
-- * For each item, cumulative requested + approved + completed allocations
--   may not exceed line_total_minor. Rejected allocations do not reserve value.
-- * Only eligible item lines may be allocated in a standard request. Delivered,
--   accessed, completed-service, and unknown lines are not refundable by this
--   standard path. Exception review must be explicit and Admin-reasoned.
-- * Sum of allocations must equal refund_requests.amount_minor exactly.
-- * At the current 0% commission contract, item Seller NET equals item gross;
--   completion must reverse Seller NET by summing item allocations per seller.
--   Existing whole-payment proportional allocation is not valid for mixed carts.
--
-- This draft includes item-level completion logic for disposable review only.
-- The completion RPC remains ungranted to API/service roles, calls no provider,
-- and must not be enabled in the UI or applied to Live before separate release approval.


create table if not exists public.refund_request_items (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null
    references public.refund_requests(id) on delete restrict,
  order_item_id uuid not null
    references public.order_items(id) on delete restrict,
  seller_id uuid not null
    references public.profiles(id) on delete restrict,
  delivery_type_snapshot text not null
    constraint refund_request_items_delivery_type_check
    check (delivery_type_snapshot in ('digital_file','service')),
  eligibility_class text not null
    constraint refund_request_items_eligibility_class_check
    check (eligibility_class in ('standard','exception_review')),
  amount_minor bigint not null check (amount_minor > 0),
  created_at timestamptz not null default now(),
  unique (refund_request_id, order_item_id)
);

-- Upgrade-safe for a disposable schema where an earlier version of this
-- review draft may already have been applied. Never infer missing historical
-- eligibility from a parent request: ambiguous rows fail closed.
alter table public.refund_request_items
  add column if not exists delivery_type_snapshot text;
alter table public.refund_request_items
  add column if not exists eligibility_class text;

do $$
begin
  if exists(select 1 from public.refund_request_items
    where delivery_type_snapshot not in ('digital_file','service')
       or eligibility_class not in ('standard','exception_review')
       or delivery_type_snapshot is null or eligibility_class is null) then
    raise exception 'Existing refund allocations lack trustworthy delivery/eligibility snapshots';
  end if;
  if not exists(select 1 from pg_constraint
    where conname='refund_request_items_delivery_type_check'
      and conrelid='public.refund_request_items'::regclass) then
    alter table public.refund_request_items
      add constraint refund_request_items_delivery_type_check
      check (delivery_type_snapshot in ('digital_file','service'));
  end if;
  if not exists(select 1 from pg_constraint
    where conname='refund_request_items_eligibility_class_check'
      and conrelid='public.refund_request_items'::regclass) then
    alter table public.refund_request_items
      add constraint refund_request_items_eligibility_class_check
      check (eligibility_class in ('standard','exception_review'));
  end if;
end $$;
alter table public.refund_request_items
  alter column delivery_type_snapshot set not null,
  alter column eligibility_class set not null;

create unique index if not exists refund_request_items_one_item_per_request_idx
  on public.refund_request_items(refund_request_id);

create index if not exists refund_request_items_item_idx
  on public.refund_request_items(order_item_id, refund_request_id);
create index if not exists refund_request_items_seller_idx
  on public.refund_request_items(seller_id, refund_request_id);

alter table public.refund_request_items enable row level security;

drop policy if exists refund_request_items_customer_admin_read
  on public.refund_request_items;
create policy refund_request_items_customer_admin_read
  on public.refund_request_items
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.refund_requests rr
      where rr.id=refund_request_items.refund_request_id
        and rr.customer_id=(select auth.uid())
    )
  );

revoke all on public.refund_request_items from public, anon, authenticated;
grant select on public.refund_request_items to authenticated;

-- The table is append-only to browser callers. Only the trusted request RPC
-- should insert rows; no browser INSERT/UPDATE/DELETE grant is provided.
-- A database trigger also prevents later mutation, including privileged
-- application mistakes. Controlled archival/deletion requires a separate,
-- audited maintenance procedure and is not part of the refund lifecycle.
create or replace function public.guard_refund_request_item_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Refund item allocations are immutable';
end;
$$;

revoke all on function public.guard_refund_request_item_immutable()
  from public, anon, authenticated;
drop trigger if exists refund_request_items_immutable
  on public.refund_request_items;
create trigger refund_request_items_immutable
before update or delete on public.refund_request_items
for each row execute function public.guard_refund_request_item_immutable();


-- Required request-RPC validation before inserting allocations:
-- 1. Reject null/non-array/empty JSON; reject duplicate or unknown item IDs.
-- 2. Lock payment, order, and all order_items in stable UUID order.
-- 3. Resolve seller_id and line_total_minor from locked order_items.
-- 4. Reject item lines whose delivery snapshot is unknown or not eligible for
--    standard refund; classify exception lines for explicit Admin review only.
-- 5. For each item, reserve only its remaining line value:
--      line_total_minor - SUM(allocation.amount_minor)
--    across requests with status in ('requested','approved','completed').
-- 6. Require each submitted amount <= that remaining value.
-- 7. Require SUM(submitted item amounts) = p_amount_minor exactly.
-- 8. Insert refund_requests and refund_request_items in the same transaction.
--
-- Required completion-RPC replacement before any enablement:
-- * Keep the existing payment -> order -> items -> refund lock order.
-- * Aggregate this request's item allocations by seller_id.
-- * Verify seller_id still equals the immutable order_items.seller_id.
-- * Post Seller NET debit equal to each seller's allocated amount (0% policy).
-- * Verify total seller debits equal request amount and balanced journal.
-- * Update payment/order cumulative refund states only after reconciliation.
-- * Preserve maker-checker: completer differs from approver.

-- ============================================================
-- NEXT REVIEWED COMPONENT
-- ============================================================

-- ITEM-LEVEL REFUND REQUEST RPC — REVIEW DRAFT ONLY.
-- Depends on combined_delivery_refund_request_review_2026-12-21.sql and
-- refund_item_allocation_schema_2026-12-21.sql. Disposable DB only.
-- Does not enable refund completion, call providers, or move money.


-- Retire the amount-only API so clients cannot create unallocated refund rows.
create or replace function public.request_order_refund(
  p_payment_record_id uuid,
  p_amount_minor bigint,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'Item-level refund allocations are required; amount-only refund requests are disabled';
end;
$$;
revoke all on function public.request_order_refund(uuid,bigint,text)
  from public,anon,authenticated;

create or replace function public.request_order_refund_items(
  p_payment_record_id uuid,
  p_allocations jsonb,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_payment public.payment_records%rowtype;
  v_order public.orders%rowtype;
  v_refund_id uuid;
  v_amount bigint;
  v_reserved_payment bigint;
  v_item_count integer;
  v_exception_count integer;
  v_standard_count integer;
  v_unknown_count integer;
  v_review_class text;
  v_bad_count integer;
begin
  if v_actor is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_reason,''))) not between 5 and 500
     or p_allocations is null
     or jsonb_typeof(p_allocations) is distinct from 'array'
     or jsonb_array_length(p_allocations)<1 then
    raise exception 'A valid reason and at least one order-item allocation are required';
  end if;

  if exists (
    select 1 from jsonb_to_recordset(p_allocations)
      as x(order_item_id uuid,amount_minor bigint)
    where x.order_item_id is null or x.amount_minor is null or x.amount_minor<=0
  ) then
    raise exception 'Every item allocation requires a valid item ID and positive amount';
  end if;
  if (select count(*) from jsonb_to_recordset(p_allocations)
        as x(order_item_id uuid,amount_minor bigint))
     <> (select count(distinct order_item_id) from jsonb_to_recordset(p_allocations)
        as x(order_item_id uuid,amount_minor bigint)) then
    raise exception 'Duplicate order item allocations are not allowed';
  end if;
  if jsonb_array_length(p_allocations)<>1 then
    raise exception 'Each refund request must target exactly one order item';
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
  if not exists(select 1 from public.profiles p
    where p.id=v_actor and p.role='customer' and p.is_active=true) then
    raise exception 'Active customer account required';
  end if;
  if v_order.status not in ('paid','processing','completed') then
    raise exception 'Only paid, processing or completed orders can be considered for refund';
  end if;

  -- Global item lock in deterministic UUID order serializes competing refund
  -- requests and trusted fulfilment/access writers that lock order then item.
  perform oi.id from public.order_items oi
   where oi.order_id=v_order.id order by oi.id for update;

  if exists (
    select 1
    from jsonb_to_recordset(p_allocations)
      as x(order_item_id uuid,amount_minor bigint)
    left join public.order_items oi
      on oi.id=x.order_item_id and oi.order_id=v_order.id
    where oi.id is null
  ) then
    raise exception 'One or more allocated items do not belong to this order';
  end if;

  select count(*)::integer,
         count(*) filter(where oi.delivery_type_snapshot='unknown')::integer,
         count(*) filter(where
           exists(select 1 from public.digital_access_grants dag
             where dag.order_item_id=oi.id)
           or exists(select 1 from public.service_delivery_events sde
             where sde.order_item_id=oi.id
               and sde.event_type in ('started','completed'))
           or (oi.delivery_type_snapshot='service' and v_order.status='completed')
         )::integer
    into v_item_count,v_unknown_count,v_exception_count
    from public.order_items oi
    join jsonb_to_recordset(p_allocations)
      as x(order_item_id uuid,amount_minor bigint)
      on x.order_item_id=oi.id
   where oi.order_id=v_order.id;

  if v_item_count<>jsonb_array_length(p_allocations) then
    raise exception 'Item allocation resolution failed';
  end if;
  if v_unknown_count>0 then
    raise exception 'Legacy unknown-delivery items cannot be refunded automatically';
  end if;

  -- A request may contain only one eligibility class. Do not let an exception
  -- line silently pull otherwise-standard items into the same review/refund.
  v_standard_count:=v_item_count-v_exception_count;
  if v_exception_count>0 and v_standard_count>0 then
    raise exception 'Standard and exception-review item allocations cannot be mixed';
  end if;
  v_review_class:=case when v_exception_count=v_item_count
    then 'exception_review' else 'standard' end;

  -- The approved seven-day digital-product deadline applies even when an
  -- accessed file is routed to exception review. Exception review changes
  -- the decision path, not the customer's filing deadline.
  if exists (
    select 1
      from public.order_items oi
      join jsonb_to_recordset(p_allocations)
        as x(order_item_id uuid,amount_minor bigint)
        on x.order_item_id=oi.id
     where oi.order_id=v_order.id
       and oi.delivery_type_snapshot='digital_file'
  ) and (now() at time zone 'Asia/Dhaka')>
        ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days') then
    raise exception 'Digital product refund requests must be submitted within 7 days';
  end if;

  if v_review_class='standard' then
    if v_order.created_at>now()
       or (now() at time zone 'Asia/Dhaka')>
          ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days') then
      raise exception 'Standard refund requests must be submitted within 7 days of order creation';
    end if;
  end if;

  -- Reserve each line independently. Rejected requests release their reservation;
  -- requested, approved and completed allocations remain reserved.
  select count(*) into v_bad_count
  from (
    select x.order_item_id,x.amount_minor,oi.line_total_minor,
      coalesce((
        select sum(rri.amount_minor)
        from public.refund_request_items rri
        join public.refund_requests rr on rr.id=rri.refund_request_id
        where rri.order_item_id=oi.id
          and rr.status in ('requested','approved','completed')
      ),0) as reserved_minor
    from jsonb_to_recordset(p_allocations)
      as x(order_item_id uuid,amount_minor bigint)
    join public.order_items oi
      on oi.id=x.order_item_id and oi.order_id=v_order.id
  ) q
  where q.amount_minor > q.line_total_minor-q.reserved_minor;
  if v_bad_count>0 then
    raise exception 'One or more item allocations exceed the remaining refundable line value';
  end if;

  select sum(amount_minor)::bigint into v_amount
  from jsonb_to_recordset(p_allocations)
    as x(order_item_id uuid,amount_minor bigint);
  if v_amount is null or v_amount<=0 then
    raise exception 'Total item allocation must be positive';
  end if;

  -- The payment row is already locked above, so this aggregate serializes
  -- concurrent requests across different items on the same captured payment.
  -- Requested/approved/completed refunds reserve captured funds; rejected
  -- requests release the reservation.
  select coalesce(sum(rr.amount_minor),0)::bigint
    into v_reserved_payment
    from public.refund_requests rr
   where rr.payment_record_id=v_payment.id
     and rr.status in ('requested','approved','completed');
  if v_amount > v_payment.amount_minor-v_reserved_payment then
    raise exception 'Refund allocation exceeds the remaining captured payment balance';
  end if;

  insert into public.refund_requests(
    payment_record_id,order_id,customer_id,amount_minor,customer_reason,
    review_class,eligibility_checked_at
  ) values(v_payment.id,v_order.id,v_actor,v_amount,trim(p_reason),
           v_review_class,now())
  returning id into v_refund_id;

  insert into public.refund_request_items(
    refund_request_id,order_item_id,seller_id,
    delivery_type_snapshot,eligibility_class,amount_minor
  )
  select v_refund_id,oi.id,oi.seller_id,oi.delivery_type_snapshot,
    case when exists(select 1 from public.digital_access_grants dag
        where dag.order_item_id=oi.id)
      or exists(select 1 from public.service_delivery_events sde
        where sde.order_item_id=oi.id
          and sde.event_type in ('started','completed'))
      or (oi.delivery_type_snapshot='service' and v_order.status='completed')
      then 'exception_review' else 'standard' end,
    x.amount_minor
  from jsonb_to_recordset(p_allocations)
    as x(order_item_id uuid,amount_minor bigint)
  join public.order_items oi
    on oi.id=x.order_item_id and oi.order_id=v_order.id
  order by oi.id;

  insert into public.refund_events(refund_request_id,actor_id,event_type,details)
  values(v_refund_id,v_actor,'requested',
    jsonb_build_object(
      'amount_minor',v_amount,
      'reason',trim(p_reason),
      'review_class',v_review_class,
      'item_count',v_item_count
    ));
  return v_refund_id;
end;
$$;

revoke all on function public.request_order_refund_items(uuid,jsonb,text)
  from public,anon,authenticated;
grant execute on function public.request_order_refund_items(uuid,jsonb,text)
  to authenticated;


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
  v_item public.order_items%rowtype;
  v_item_id uuid;
  v_item_count integer;
  v_payment_tx uuid;
  v_refund_tx uuid;
  v_cash uuid;
  v_cumulative_before bigint;
  v_cumulative_after bigint;
  v_prior_adjustment_total bigint;
  v_original_seller_total bigint;
  v_delta_total bigint := 0;
  v_seller record;
  v_seller_account_id uuid;
  v_seller_account_count integer;
  v_original_seller_net bigint;
  v_prior_seller_adjusted bigint;
  v_seller_delta bigint;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if length(trim(coalesce(p_provider_reference,''))) not between 4 and 200
     or length(trim(coalesce(p_proof_reference,''))) not between 8 and 500
     or length(trim(coalesce(p_reason,''))) not between 5 and 500 then
    raise exception 'Provider refund reference, proof reference and reason are required';
  end if;

  -- Global lock order: payment -> order -> all order items by UUID -> refund
  -- request -> its immutable allocation. This serializes refund completion with
  -- requests, fulfilment/access evidence, and other settlement attempts.
  select payment_record_id,order_id
    into v_payment_id,v_order_id
    from public.refund_requests
   where id=p_refund_request_id;
  if v_payment_id is null or v_order_id is null then
    raise exception 'Refund request not found';
  end if;

  select * into v_payment from public.payment_records
   where id=v_payment_id for update;
  if not found or v_payment.status not in ('verified','partially_refunded') then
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
  if v_refund.approved_by is null or v_refund.reviewed_at is null
     or v_refund.review_reason is null then
    raise exception 'Refund approval attribution and reason are required';
  end if;
  if v_refund.approved_by=v_actor then
    raise exception 'A different administrator must confirm refund completion';
  end if;
  if v_refund.order_id<>v_order.id
     or v_refund.customer_id<>v_order.customer_id
     or v_payment.order_id<>v_order.id then
    raise exception 'Refund payment/order/customer linkage is inconsistent';
  end if;

  select count(*)::integer into v_item_count
    from public.refund_request_items
   where refund_request_id=v_refund.id;
  if v_item_count<>1 then
    raise exception 'Exactly one immutable order-item allocation is required for completion';
  end if;
  select order_item_id into v_item_id
    from public.refund_request_items
   where refund_request_id=v_refund.id
   for update;
  select * into v_item from public.order_items
   where id=v_item_id and order_id=v_order.id;
  if not found or v_item.delivery_type_snapshot='unknown' then
    raise exception 'Refund item is missing or has unknown delivery history';
  end if;

  if v_refund.review_class='standard' then
    if v_order.created_at>now()
       or (now() at time zone 'Asia/Dhaka')>
          ((v_order.created_at at time zone 'Asia/Dhaka')+interval '7 days')
       or exists(select 1 from public.digital_access_grants dag
          where dag.order_item_id=v_item.id)
       or exists(select 1 from public.service_delivery_events sde
          where sde.order_item_id=v_item.id
            and sde.event_type in ('started','completed'))
       or (v_item.delivery_type_snapshot='service' and v_order.status='completed') then
      raise exception 'Standard refund eligibility changed; completion is blocked for special review';
    end if;
  elsif v_refund.review_class<>'exception_review' then
    raise exception 'Unknown refund review class';
  end if;

  if v_payment.amount_minor<=0 or v_payment.currency<>'BDT'
     or v_order.currency<>'BDT'
     or v_order.total_minor<>v_payment.amount_minor
     or v_order.subtotal_minor<>v_payment.amount_minor
     -- The legacy column name is retained: under the approved 0% Marketplace-fee
   -- contract, commission_minor stores total Seller NET, not a Marketplace fee.
      or v_order.commission_minor<>v_payment.amount_minor then
    raise exception 'Refund is blocked: original payment does not satisfy the approved 0%% Seller NET accounting contract';
  end if;
  if v_refund.amount_minor<=0 then
    raise exception 'Refund amount must be positive';
  end if;

  select coalesce(sum(amount_minor),0)::bigint
    into v_cumulative_before
    from public.refund_requests
   where payment_record_id=v_payment.id
     and status='completed'
     and id<>v_refund.id;
  v_cumulative_after:=v_cumulative_before+v_refund.amount_minor;
  if v_cumulative_after>v_payment.amount_minor then
    raise exception 'Cumulative completed refunds cannot exceed captured gross';
  end if;

  if exists(select 1 from public.ledger_transactions
    where reference_type='order_refund' and reference_id=v_refund.id) then
    raise exception 'Refund journal already exists; manual reconciliation is required';
  end if;
  if exists(select 1 from public.refund_seller_adjustments
    where refund_request_id=v_refund.id) then
    raise exception 'Seller NET adjustment already exists for this refund; manual reconciliation is required';
  end if;

  select id into v_payment_tx from public.ledger_transactions
   where reference_type='order_payment' and reference_id=v_order.id;
  if v_payment_tx is null then
    raise exception 'Original payment journal is missing';
  end if;

  select id into v_cash
    from public.ledger_accounts
   where code='1000' and account_type='asset'
     and currency='BDT' and is_active;
  if v_cash is null or
     (select count(*) from public.ledger_accounts
       where code='1000' and account_type='asset'
         and currency='BDT' and is_active)<>1 then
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
    raise exception 'Original Seller Payable credits do not equal captured gross under the approved 0%% policy';
  end if;
  if exists(
    select 1 from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
    where e.transaction_id=v_payment_tx
      and a.code in ('2200','4000')
      and e.credit_minor>0
  ) then
    raise exception 'Original payment journal contains retained residual or Marketplace income contrary to the 0%% policy';
  end if;

  select coalesce(sum(a.amount_minor),0)::bigint
    into v_prior_adjustment_total
    from public.refund_seller_adjustments a
    join public.refund_requests r on r.id=a.refund_request_id
   where r.payment_record_id=v_payment.id;
  if v_prior_adjustment_total<>v_cumulative_before then
    raise exception 'Prior Seller NET adjustments do not reconcile to completed refund total';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values('order_refund',v_refund.id,
    'Externally confirmed item-level customer refund; Seller NET reversal',v_actor)
  returning id into v_refund_tx;

  for v_seller in
    select seller_id,seller_net_reversal_minor
      from public.calculate_refund_item_seller_net_deltas(v_refund.id)
     order by seller_id
  loop
    select count(distinct a.id)::integer,
           (array_agg(distinct a.id))[1],
           coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint
      into v_seller_account_count,v_seller_account_id,v_original_seller_net
      from public.ledger_entries e
      join public.ledger_accounts a on a.id=e.account_id
     where e.transaction_id=v_payment_tx
       and a.seller_id=v_seller.seller_id
       and a.account_type='liability'
       and a.currency='BDT';
    if v_seller_account_count<>1 or v_seller_account_id is null
       or v_original_seller_net<=0 then
      raise exception 'Original Seller Payable account is missing or ambiguous for seller %',v_seller.seller_id;
    end if;

    select coalesce(sum(a.amount_minor),0)::bigint
      into v_prior_seller_adjusted
      from public.refund_seller_adjustments a
      join public.refund_requests r on r.id=a.refund_request_id
     where r.payment_record_id=v_payment.id
       and a.seller_id=v_seller.seller_id;

    v_seller_delta:=v_seller.seller_net_reversal_minor;
    if v_seller_delta<0
       or v_prior_seller_adjusted+v_seller_delta>v_original_seller_net then
      raise exception 'Cumulative Seller NET reversal exceeds original payable for seller %',v_seller.seller_id;
    end if;
    if v_seller_delta>0 then
      insert into public.refund_seller_adjustments(
        refund_request_id,seller_id,amount_minor
      ) values(v_refund.id,v_seller.seller_id,v_seller_delta);
      insert into public.ledger_entries(
        transaction_id,account_id,debit_minor,credit_minor
      ) values(v_refund_tx,v_seller_account_id,v_seller_delta,0);
      v_delta_total:=v_delta_total+v_seller_delta;
    end if;
  end loop;

  if v_delta_total<>v_refund.amount_minor then
    raise exception 'Item-level Seller NET reversal does not equal the customer refund amount';
  end if;

  insert into public.ledger_entries(
    transaction_id,account_id,debit_minor,credit_minor
  ) values(v_refund_tx,v_cash,0,v_refund.amount_minor);

  if not public.ledger_transaction_is_balanced(v_refund_tx) then
    raise exception 'Item-level refund reversal journal is not balanced';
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
      'cumulative_refunds_minor',v_cumulative_after,
      'order_item_id',v_item.id,
      'seller_id',(select seller_id from public.refund_request_items
                    where refund_request_id=v_refund.id)
    ));
end;
$function$;

revoke all on function public.admin_complete_order_refund(uuid,text,text,text)
  from public,anon,authenticated,service_role;
-- No EXECUTE grant: only the disposable test database owner invokes this draft.

commit;
