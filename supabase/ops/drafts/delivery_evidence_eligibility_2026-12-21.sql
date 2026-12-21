-- TAKIYAHUB DELIVERY EVIDENCE — REVIEW DRAFT ONLY
-- Branch-only design artifact. NOT a canonical migration. DO NOT APPLY TO LIVE.
-- Preconditions: Marketplace migrations 001-014 are present in a disposable test DB.
-- Purpose: preserve item-time delivery type and record trusted access/service events.
-- Refund and digital file transfer remain disabled. This draft does not issue signed URLs.

begin;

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
    from public.profiles where id=v_customer
    for share;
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

commit;

-- Integration contract (not implemented here):
-- 1) Server authenticates customer JWT and resolves owned paid order item.
-- 2) Server creates short-lived signed URL from private bucket.
-- 3) Server calls record_digital_access_grant using service_role.
-- 4) Server returns URL only if step 3 succeeds; otherwise discards URL.
-- 5) Never expose service_role or allow browser invocation of the RPC.
-- 6) Refund request/review RPC must lock payment -> order -> item and reject
--    ordinary eligibility if any digital_access_grants row exists, or if a
--    service started/completed event exists. Historical 'unknown' fails closed.
