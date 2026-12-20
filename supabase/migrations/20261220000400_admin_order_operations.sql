-- TakiyaHub admin order operations.
-- Apply after migrations 001-003. No refund or payout is enabled here.
-- Only verified paid orders may advance through fulfilment; browser clients
-- cannot directly update orders.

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
  if p_next_status not in ('processing','completed') then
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

  update public.orders set status=p_next_status,updated_at=now()
  where id=p_order_id;
end $$;
revoke all on function public.admin_advance_order(uuid,public.order_status,text) from public,anon;
grant execute on function public.admin_advance_order(uuid,public.order_status,text) to authenticated;

-- Keep direct order mutations closed to browser roles. RLS permits admin read.
revoke insert,update,delete on public.orders from anon,authenticated;
grant select on public.orders to authenticated;
