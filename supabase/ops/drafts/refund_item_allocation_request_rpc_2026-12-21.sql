-- ITEM-LEVEL REFUND REQUEST + COMPLETION — DISPOSABLE RELEASE-GATE DRAFT.
-- The completion RPC has no API/service-role EXECUTE grant; no provider is called.
begin;

-- Retire the legacy amount-only refund API; every request must carry an item allocation.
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

commit;
