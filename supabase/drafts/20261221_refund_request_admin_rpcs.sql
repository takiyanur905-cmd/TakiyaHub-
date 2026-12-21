-- TakiyaHub Refund System — customer request + admin review RPC draft
-- DRAFT ONLY. Depends on supabase/drafts/20261221_refund_schema.sql.
-- Do not apply to primary or staging until the complete refund lifecycle is reviewed.
-- No provider API calls or automatic payment transfers are performed here.

begin;

create or replace function public.request_order_refund(
  p_order_id uuid,
  p_lines jsonb,
  p_reason text,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_profile_role public.account_role;
  v_profile_active boolean;
  v_order public.orders%rowtype;
  v_payment public.payment_records%rowtype;
  v_existing public.refund_requests%rowtype;
  v_refund_id uuid;
  v_item record;
  v_line_count integer := 0;
  v_total bigint := 0;
  v_existing_total bigint;
  v_existing_line_count integer;
  v_prior bigint;
  v_remaining bigint;
begin
  if v_actor is null then
    raise exception 'Authentication required';
  end if;

  select role,is_active into v_profile_role,v_profile_active
    from public.profiles where id=v_actor;
  if not found or v_profile_role <> 'customer' or v_profile_active is distinct from true then
    raise exception 'Active customer account required';
  end if;

  if p_order_id is null
     or p_lines is null
     or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) < 1
     or jsonb_array_length(p_lines) > 100 then
    raise exception 'Refund must contain between 1 and 100 order lines';
  end if;
  if p_reason is null or length(trim(p_reason)) < 5 or length(trim(p_reason)) > 1000 then
    raise exception 'Refund reason must contain 5 to 1000 characters';
  end if;
  if p_idempotency_key is null
     or length(trim(p_idempotency_key)) < 8
     or length(trim(p_idempotency_key)) > 120 then
    raise exception 'A valid idempotency key is required';
  end if;

  -- Serialize identical customer keys even if callers race on different orders.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_actor::text || ':' || trim(p_idempotency_key), 0)
  );

  select * into v_order
    from public.orders
   where id=p_order_id
   for update;
  if not found or v_order.customer_id <> v_actor then
    raise exception 'Order not found for this customer';
  end if;
  if v_order.status not in ('paid','processing','completed') then
    raise exception 'Only paid orders can be refunded';
  end if;
  if v_order.currency <> 'BDT' then
    raise exception 'Only BDT refunds are supported';
  end if;

  -- Resolve an existing idempotency key before checking current payment
  -- status. A retry after successful completion must return the original ID,
  -- even though the payment is now partially_refunded or refunded.
  select * into v_existing
    from public.refund_requests
   where customer_id=v_actor and customer_idempotency_key=trim(p_idempotency_key)
   for update;
  if found then
    select coalesce(sum(gross_refund_minor),0)::bigint,count(*)::integer
      into v_existing_total,v_existing_line_count
      from public.refund_request_lines
     where refund_request_id=v_existing.id;

    -- Compare the complete (order_item_id, amount) set in both directions.
    -- This rejects duplicated input lines and missing/substituted order items.
    if v_existing.order_id <> p_order_id
       or v_existing.reason <> trim(p_reason)
       or v_existing_line_count <> jsonb_array_length(p_lines)
       or v_existing_total <> (
         select coalesce(sum((x.value->>'gross_refund_minor')::bigint),0)::bigint
           from jsonb_array_elements(p_lines) x(value)
       )
       or exists (
         select 1
           from (
             select (x.value->>'order_item_id')::uuid as order_item_id,
                    (x.value->>'gross_refund_minor')::bigint as gross_refund_minor
               from jsonb_array_elements(p_lines) x(value)
           ) supplied
           full join (
             select rl.order_item_id, rl.gross_refund_minor
               from public.refund_request_lines rl
              where rl.refund_request_id=v_existing.id
           ) stored using (order_item_id)
          where supplied.order_item_id is null
             or stored.order_item_id is null
             or supplied.gross_refund_minor <> stored.gross_refund_minor
       ) then
      raise exception 'Idempotency key was already used for a different refund request';
    end if;
    return v_existing.id;
  end if;

  select * into v_payment
    from public.payment_records
   where order_id=p_order_id
     and status in ('verified','partially_refunded')
     and currency='BDT'
     and amount_minor=v_order.total_minor
   order by verified_at desc nulls last, id
   limit 1
   for update;
  if not found then
    raise exception 'A verified refundable payment is required';
  end if;

  -- Reject malformed lines and duplicate order_item_id values before inserting.
  if exists (
    select 1 from jsonb_array_elements(p_lines) x(value)
     where jsonb_typeof(x.value) <> 'object'
        or nullif(x.value->>'order_item_id','') is null
        or nullif(x.value->>'gross_refund_minor','') is null
  ) then
    raise exception 'Each refund line requires order_item_id and gross_refund_minor';
  end if;
  if exists (
    select 1
      from jsonb_array_elements(p_lines) x(value)
     group by x.value->>'order_item_id'
    having count(*) > 1
  ) then
    raise exception 'Duplicate order items are not allowed in one refund';
  end if;

  for v_item in
    select (x.value->>'order_item_id')::uuid as order_item_id,
           (x.value->>'gross_refund_minor')::bigint as gross_refund_minor
      from jsonb_array_elements(p_lines) x(value)
     order by (x.value->>'order_item_id')::uuid
  loop
    if v_item.gross_refund_minor is null or v_item.gross_refund_minor <= 0 then
      raise exception 'Each refund line amount must be positive';
    end if;

    if not exists (
      select 1 from public.order_items oi
       where oi.id=v_item.order_item_id and oi.order_id=p_order_id
    ) then
      raise exception 'Refund line does not belong to the selected order';
    end if;

    select oi.line_total_minor
      into v_remaining
      from public.order_items oi
     where oi.id=v_item.order_item_id;

    select coalesce(sum(rl.gross_refund_minor),0)::bigint
      into v_prior
      from public.refund_request_lines rl
      join public.refund_requests rr on rr.id=rl.refund_request_id
     where rl.order_item_id=v_item.order_item_id
       and rr.status in ('requested','approved','processing','completed');

    if v_item.gross_refund_minor > v_remaining-v_prior then
      raise exception 'Requested refund exceeds the remaining refundable amount for an order line';
    end if;

    v_total := v_total + v_item.gross_refund_minor;
    v_line_count := v_line_count + 1;
  end loop;

  if v_total <= 0 or v_total > v_payment.amount_minor then
    raise exception 'Refund total is outside the refundable payment amount';
  end if;

  insert into public.refund_requests(
    order_id,payment_record_id,customer_id,currency,amount_minor,
    status,reason,customer_idempotency_key
  ) values (
    p_order_id,v_payment.id,v_actor,'BDT',v_total,
    'requested',trim(p_reason),trim(p_idempotency_key)
  ) returning id into v_refund_id;

  insert into public.refund_request_lines(
    refund_request_id,order_item_id,seller_id,gross_refund_minor
  )
  select v_refund_id,oi.id,oi.seller_id,(x.value->>'gross_refund_minor')::bigint
    from jsonb_array_elements(p_lines) x(value)
    join public.order_items oi
      on oi.id=(x.value->>'order_item_id')::uuid
     and oi.order_id=p_order_id;

  insert into public.refund_events(
    refund_request_id,actor_id,event_type,from_status,to_status,note,metadata
  ) values (
    v_refund_id,v_actor,'requested',null,'requested',trim(p_reason),
    jsonb_build_object('line_count',v_line_count,'amount_minor',v_total)
  );

  return v_refund_id;
end
$function$;

create or replace function public.admin_review_refund_request(
  p_refund_request_id uuid,
  p_action text,
  p_admin_note text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_refund public.refund_requests%rowtype;
  v_next_status text;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if p_action not in ('approve','reject') then
    raise exception 'Refund review action must be approve or reject';
  end if;
  if p_admin_note is not null and length(trim(p_admin_note)) > 1000 then
    raise exception 'Admin note must be 1000 characters or fewer';
  end if;
  if p_action='reject' and (p_admin_note is null or length(trim(p_admin_note)) < 5) then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;

  select * into v_refund
    from public.refund_requests
   where id=p_refund_request_id
   for update;
  if not found then
    raise exception 'Refund request not found';
  end if;
  if v_refund.status <> 'requested' then
    raise exception 'Only requested refunds can be approved or rejected';
  end if;

  v_next_status := case when p_action='approve' then 'approved' else 'rejected' end;

  update public.refund_requests
     set status=v_next_status,
         reviewed_by=v_actor,
         reviewed_at=now(),
         admin_note=nullif(trim(p_admin_note),''),
         updated_at=now()
   where id=p_refund_request_id;

  insert into public.refund_events(
    refund_request_id,actor_id,event_type,from_status,to_status,note,metadata
  ) values (
    p_refund_request_id,v_actor,v_next_status,'requested',v_next_status,
    nullif(trim(p_admin_note),''),
    jsonb_build_object('review_action',p_action)
  );
end
$function$;

revoke all on function public.request_order_refund(uuid,jsonb,text,text) from public, anon;
revoke all on function public.admin_review_refund_request(uuid,text,text) from public, anon;
grant execute on function public.request_order_refund(uuid,jsonb,text,text) to authenticated;
grant execute on function public.admin_review_refund_request(uuid,text,text) to authenticated;

commit;

-- Runtime test gates before any deployment:
-- 1. customer A cannot refund customer B's order.
-- 2. inactive accounts and seller/admin accounts cannot submit customer refunds.
-- 3. payment must be verified or partially_refunded and reconcile to order total.
-- 4. duplicate idempotency key with identical payload returns the same request id.
-- 5. duplicate key with changed order/reason/lines fails.
-- 6. duplicate item lines, malformed JSON, non-positive amounts, and foreign items fail.
-- 7. per-item cumulative requested+approved+processing+completed refunds never exceed line total.
-- 8. two concurrent requests for the same order serialize and cannot over-refund.
-- 9. rejected/failed/cancelled requests release reserved refundable amount.
-- 10. customer cannot directly insert/update/delete refund rows or events.
-- 11. only active admins can approve/reject; only requested requests transition.
-- 12. event history is append-only.
-- 13. no commission rate is invented; settlement must use orders.commission_minor.
