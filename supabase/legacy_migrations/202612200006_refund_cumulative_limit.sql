-- TakiyaHub refund cumulative-limit hardening.
-- Apply after migrations 001 through 005.
-- Prevents multiple partial refund requests from exceeding the paid order total.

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
  v_already_processed bigint := 0;
  v_remaining bigint;
  v_refund public.refund_requests%rowtype;
begin
  if v_actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_reason,''))) < 5 or length(p_reason) > 1000 then
    raise exception 'Please provide a reason between 5 and 1000 characters';
  end if;

  -- Serialize refund requests for this order to prevent concurrent over-refunds.
  select * into v_order
  from public.orders
  where id = p_order_id and buyer_id = v_actor
  for update;
  if not found then raise exception 'Order not found'; end if;
  if v_order.payment_status <> 'paid'
     or v_order.status not in ('paid','fulfilled','partially_refunded') then
    raise exception 'Only paid orders can be submitted for refund review';
  end if;

  if exists (
    select 1 from public.refund_requests
    where order_id = p_order_id and status in ('pending','approved')
  ) then
    raise exception 'An active refund request already exists';
  end if;

  select coalesce(sum(requested_amount_minor),0)
    into v_already_processed
  from public.refund_requests
  where order_id = p_order_id and status = 'processed';

  v_remaining := v_order.subtotal_minor - v_already_processed;
  if v_remaining <= 0 then
    raise exception 'The refundable order balance has already been exhausted';
  end if;

  -- A null amount means "request the remaining refundable balance".
  v_amount := coalesce(p_amount_minor, v_remaining);
  if v_amount < 1 or v_amount > v_remaining then
    raise exception 'Refund amount exceeds the remaining refundable balance';
  end if;

  insert into public.refund_requests(order_id,buyer_id,reason,requested_amount_minor)
  values(p_order_id,v_actor,trim(p_reason),v_amount)
  returning * into v_refund;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_actor,'refund_requested','refund_request',v_refund.id::text,
    jsonb_build_object(
      'order_id',p_order_id,
      'amount_minor',v_amount,
      'remaining_before_request_minor',v_remaining
    ));
  return v_refund;
end;
$$;

revoke all on function public.request_order_refund(uuid,text,bigint) from public, anon;
grant execute on function public.request_order_refund(uuid,text,bigint) to authenticated;
