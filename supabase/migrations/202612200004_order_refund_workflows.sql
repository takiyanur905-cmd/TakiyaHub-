-- TakiyaHub order lifecycle foundation.
-- Apply after migrations 001, 002 and 003.
-- No payment confirmation is performed here. Orders remain unpaid until a
-- separately verified payment-provider webhook is implemented and configured.

create table if not exists public.platform_settings (
  setting_key text primary key,
  setting_value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);

-- Commission is deliberately unconfigured until the owner chooses a rate.
insert into public.platform_settings(setting_key, setting_value)
values ('commission_bps', '{"value": null}'::jsonb)
on conflict (setting_key) do nothing;

create table if not exists public.refund_requests (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  buyer_id uuid not null references public.profiles(id),
  reason text not null,
  requested_amount_minor bigint not null check (requested_amount_minor > 0),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','processed')),
  reviewer_id uuid references public.profiles(id),
  review_note text,
  reviewed_at timestamptz,
  processed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists refund_requests_order_idx
on public.refund_requests(order_id, created_at desc);

alter table public.platform_settings enable row level security;
alter table public.refund_requests enable row level security;

drop policy if exists platform_settings_admin_read on public.platform_settings;
create policy platform_settings_admin_read on public.platform_settings
for select to authenticated using (public.is_admin());

drop policy if exists refund_requests_buyer_admin_read on public.refund_requests;
create policy refund_requests_buyer_admin_read on public.refund_requests
for select to authenticated using (buyer_id = auth.uid() or public.is_admin());

revoke all on public.platform_settings, public.refund_requests from anon, authenticated;
grant select on public.platform_settings, public.refund_requests to authenticated;

-- Create an unpaid order from approved products. Prices and commission are
-- calculated from database records, never trusted from the browser.
create or replace function public.create_marketplace_order(p_items jsonb)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_buyer uuid := auth.uid();
  v_order public.orders%rowtype;
  v_commission_bps integer;
  v_subtotal bigint := 0;
  v_commission bigint := 0;
  v_seller_due bigint := 0;
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty integer;
  v_count integer := 0;
begin
  if v_buyer is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not exists(select 1 from public.profiles where id = v_buyer and role = 'customer' and account_status = 'active')
     and not exists(select 1 from public.profiles where id = v_buyer and role = 'seller' and account_status = 'active') then
    raise exception 'Active customer account required';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'Order must contain between 1 and 30 items';
  end if;

  select (setting_value->>'value')::integer into v_commission_bps
  from public.platform_settings where setting_key = 'commission_bps';
  if v_commission_bps is null or v_commission_bps < 0 or v_commission_bps > 5000 then
    raise exception 'Platform commission rate has not been configured by an administrator';
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    if not (v_item ? 'product_id') or not (v_item ? 'quantity') then
      raise exception 'Each item needs product_id and quantity';
    end if;
    v_qty := (v_item->>'quantity')::integer;
    if v_qty < 1 or v_qty > 20 then raise exception 'Invalid item quantity'; end if;
    select * into v_product from public.products
    where id = (v_item->>'product_id')::uuid
    for share;
    if not found or v_product.status <> 'approved' then
      raise exception 'Product is unavailable';
    end if;
    if not exists(select 1 from public.profiles where id = v_product.seller_id and account_status = 'active') then
      raise exception 'Seller account is inactive';
    end if;
    v_subtotal := v_subtotal + v_product.price_minor * v_qty;
    v_count := v_count + 1;
  end loop;

  if v_count <> (select count(distinct value->>'product_id') from jsonb_array_elements(p_items)) then
    raise exception 'Duplicate product IDs are not allowed';
  end if;
  if v_subtotal <= 0 or v_subtotal > 100000000000 then
    raise exception 'Order total is outside the allowed range';
  end if;

  v_commission := (v_subtotal * v_commission_bps + 5000) / 10000;
  v_seller_due := v_subtotal - v_commission;

  insert into public.orders(buyer_id, subtotal_minor, commission_minor, seller_due_minor)
  values(v_buyer, v_subtotal, v_commission, v_seller_due)
  returning * into v_order;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::integer;
    select * into v_product from public.products where id = (v_item->>'product_id')::uuid;
    insert into public.order_items(order_id, product_id, seller_id, title_snapshot,
      unit_price_minor, quantity, line_total_minor)
    values(v_order.id, v_product.id, v_product.seller_id, v_product.title,
      v_product.price_minor, v_qty, v_product.price_minor * v_qty);
  end loop;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, details)
  values(v_buyer, 'order_created', 'order', v_order.id::text,
    jsonb_build_object('order_number',v_order.order_number,'subtotal_minor',v_subtotal));
  return v_order;
end;
$$;

-- Buyers may cancel only their own unpaid/pending orders.
create or replace function public.cancel_unpaid_order(p_order_id uuid)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  select * into v_order from public.orders
  where id = p_order_id and buyer_id = v_actor
  for update;
  if not found then raise exception 'Order not found' using errcode = 'P0002'; end if;
  if v_order.payment_status <> 'unpaid' or v_order.status <> 'pending' then
    raise exception 'Only unpaid pending orders can be cancelled';
  end if;
  update public.orders set status = 'cancelled', updated_at = now()
  where id = p_order_id returning * into v_order;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values(v_actor,'unpaid_order_cancelled','order',p_order_id::text);
  return v_order;
end;
$$;

-- Requesting a refund does not move money. Actual refund processing requires
-- verified provider support, admin review and balanced ledger posting.
create or replace function public.request_order_refund(
  p_order_id uuid, p_reason text, p_amount_minor bigint default null
) returns public.refund_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount bigint;
  v_refund public.refund_requests%rowtype;
begin
  if v_actor is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if length(trim(coalesce(p_reason,''))) < 5 or length(p_reason) > 1000 then
    raise exception 'Please provide a reason between 5 and 1000 characters';
  end if;
  select * into v_order from public.orders
  where id = p_order_id and buyer_id = v_actor for update;
  if not found then raise exception 'Order not found'; end if;
  if v_order.payment_status <> 'paid' or v_order.status not in ('paid','fulfilled','partially_refunded') then
    raise exception 'Only paid orders can be submitted for refund review';
  end if;
  if exists(select 1 from public.refund_requests where order_id = p_order_id and status in ('pending','approved')) then
    raise exception 'An active refund request already exists';
  end if;
  v_amount := coalesce(p_amount_minor, v_order.subtotal_minor);
  if v_amount < 1 or v_amount > v_order.subtotal_minor then
    raise exception 'Refund amount is invalid';
  end if;
  insert into public.refund_requests(order_id,buyer_id,reason,requested_amount_minor)
  values(p_order_id,v_actor,trim(p_reason),v_amount)
  returning * into v_refund;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_actor,'refund_requested','refund_request',v_refund.id::text,
    jsonb_build_object('order_id',p_order_id,'amount_minor',v_amount));
  return v_refund;
end;
$$;

-- Admin review records a decision only; it does not claim that money was refunded.
create or replace function public.admin_review_refund_request(
  p_refund_id uuid, p_decision text, p_note text default null
) returns public.refund_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid := auth.uid();
  v_refund public.refund_requests%rowtype;
begin
  if v_admin is null or not public.is_admin() then
    raise exception 'Administrator permission required' using errcode = '42501';
  end if;
  if p_decision not in ('approved','rejected') then raise exception 'Invalid decision'; end if;
  select * into v_refund from public.refund_requests where id = p_refund_id for update;
  if not found then raise exception 'Refund request not found'; end if;
  if v_refund.status <> 'pending' then raise exception 'Refund request already reviewed'; end if;
  update public.refund_requests set status = p_decision, reviewer_id = v_admin,
    review_note = nullif(trim(coalesce(p_note,'')),''), reviewed_at = now()
  where id = p_refund_id returning * into v_refund;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_admin,'refund_'||p_decision,'refund_request',p_refund_id::text,
    jsonb_build_object('order_id',v_refund.order_id,'amount_minor',v_refund.requested_amount_minor));
  return v_refund;
end;
$$;

revoke all on function public.create_marketplace_order(jsonb) from public, anon;
revoke all on function public.cancel_unpaid_order(uuid) from public, anon;
revoke all on function public.request_order_refund(uuid,text,bigint) from public, anon;
revoke all on function public.admin_review_refund_request(uuid,text,text) from public, anon;
grant execute on function public.create_marketplace_order(jsonb) to authenticated;
grant execute on function public.cancel_unpaid_order(uuid) to authenticated;
grant execute on function public.request_order_refund(uuid,text,bigint) to authenticated;
grant execute on function public.admin_review_refund_request(uuid,text,text) to authenticated;

-- Direct client writes are forbidden; use the validated RPCs above.
revoke insert, update, delete on public.orders, public.order_items from anon, authenticated;

-- IMPORTANT: configure commission_bps only after owner approval. Example is
-- intentionally not provided here because the platform fee is a business decision.
