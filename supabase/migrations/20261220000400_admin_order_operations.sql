-- TakiyaHub admin order operations.
-- Apply after migrations 001-003. No refund or payout is enabled here.
-- Only verified paid orders may advance through fulfilment; browser clients
-- cannot directly update orders.

create table if not exists public.order_status_events (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  old_status public.order_status,
  new_status public.order_status not null,
  actor_id uuid references public.profiles(id),
  note text check (note is null or length(note) <= 500),
  changed_at timestamptz not null default now()
);
create index if not exists order_status_events_order_changed_idx
  on public.order_status_events(order_id,changed_at desc);
alter table public.order_status_events enable row level security;
drop policy if exists order_status_events_admin_read on public.order_status_events;
create policy order_status_events_admin_read on public.order_status_events
for select to authenticated using (public.is_admin());
revoke all on public.order_status_events from anon,authenticated;
grant select on public.order_status_events to authenticated;

create or replace function public.capture_order_status_change()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status is distinct from old.status then
    insert into public.order_status_events(order_id,old_status,new_status,actor_id,note)
    values(new.id,old.status,new.status,auth.uid(),nullif(current_setting('app.order_status_note',true),''));
  end if;
  return new;
end $$;
revoke all on function public.capture_order_status_change() from public,anon,authenticated;
drop trigger if exists capture_order_status_change on public.orders;
create trigger capture_order_status_change after update of status on public.orders
for each row execute function public.capture_order_status_change();

create or replace function public.admin_advance_order(
  p_order_id uuid,
  p_next_status public.order_status,
  p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_current public.order_status;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_next_status is null or p_next_status not in ('processing','completed') then
    raise exception 'Only processing or completed transitions are allowed';
  end if;
  select status into v_current
  from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;

  if not (
    (v_current='paid' and p_next_status in ('processing','completed'))
    or (v_current='processing' and p_next_status='completed')
  ) then
    raise exception 'Invalid order status transition';
  end if;

  if p_note is not null and length(trim(p_note)) > 500 then
    raise exception 'Order note must be 500 characters or fewer';
  end if;
  perform set_config('app.order_status_note',coalesce(trim(p_note),''),true);
  update public.orders set status=p_next_status,updated_at=now()
  where id=p_order_id;
end $$;
revoke all on function public.admin_advance_order(uuid,public.order_status,text) from public,anon;
grant execute on function public.admin_advance_order(uuid,public.order_status,text) to authenticated;

-- Keep direct order mutations closed to browser roles. RLS permits admin read.
revoke insert,update,delete on public.orders from anon,authenticated;
grant select on public.orders to authenticated;
