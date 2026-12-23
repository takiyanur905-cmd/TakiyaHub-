-- ITEM-LEVEL REFUND REQUEST RPC — REVIEW DRAFT ONLY.
-- Depends on combined_delivery_refund_request_review_2026-12-21.sql and
-- refund_item_allocation_schema_2026-12-21.sql. Disposable DB only.
-- Does not enable refund completion, call providers, or move money.

begin;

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


-- Customer-safe read model: payment_records is Admin-only, so customers must
-- not query it directly. This RPC returns only their own refundable item lines,
-- remaining per-item reservation, and whether special review is required.
create or replace function public.get_my_refundable_order_items()
returns table(
  order_item_id uuid,
  payment_record_id uuid,
  order_id uuid,
  order_number text,
  product_title text,
  line_total_minor bigint,
  reserved_minor bigint,
  remaining_minor bigint,
  review_class text,
  order_created_at timestamptz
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
  select oi.id,p.id,o.id,o.order_number,oi.product_title_snapshot,
         oi.line_total_minor,
         coalesce(reserved.amount_minor,0)::bigint,
         (oi.line_total_minor-coalesce(reserved.amount_minor,0))::bigint,
         case when
           exists(select 1 from public.digital_access_grants dag
             where dag.order_item_id=oi.id)
           or exists(select 1 from public.service_delivery_events sde
             where sde.order_item_id=oi.id
               and sde.event_type in ('started','completed'))
           or (oi.delivery_type_snapshot='service' and o.status='completed')
           then 'exception_review' else 'standard' end,
         o.created_at
    from public.orders o
    join public.payment_records p on p.order_id=o.id
    join public.order_items oi on oi.order_id=o.id
    left join lateral (
      select sum(rri.amount_minor)::bigint as amount_minor
        from public.refund_request_items rri
        join public.refund_requests rr on rr.id=rri.refund_request_id
       where rri.order_item_id=oi.id
         and rr.status in ('requested','approved','completed')
    ) reserved on true
   where o.customer_id=v_actor
     and o.status in ('paid','processing','completed')
     and p.status in ('verified','partially_refunded')
     and p.currency='BDT'
     and oi.delivery_type_snapshot in ('digital_file','service')
     and oi.line_total_minor>coalesce(reserved.amount_minor,0)
     and (
       oi.delivery_type_snapshot<>'digital_file'
       or now()<=(o.created_at at time zone 'Asia/Dhaka')::date::timestamp
             at time zone 'Asia/Dhaka' + interval '7 days'
     )
   order by o.created_at desc,oi.id;
end;
$function$;

revoke all on function public.get_my_refundable_order_items()
  from public,anon,service_role;
grant execute on function public.get_my_refundable_order_items()
  to authenticated;

commit;
