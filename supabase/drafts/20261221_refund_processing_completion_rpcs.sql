-- TakiyaHub Refund System — processing + accounting completion RPCs
-- DRAFT ONLY. Depends on 20261221_refund_schema.sql and
-- 20261221_refund_request_admin_rpcs.sql. Never apply to production yet.
-- Uses existing ledger accounts: 1000 Payment Clearing, 4000 Marketplace
-- Commission Revenue, and seller-specific liability accounts. Account 2100
-- Customer Refund Payable exists but is intentionally not used: this RPC posts
-- only after an external refund is confirmed, so it books the completed cash
-- outflow directly and does not create an intermediate payable.

begin;

create or replace function public.admin_mark_refund_processing(
  p_refund_request_id uuid,
  p_admin_note text default null
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_refund public.refund_requests%rowtype;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if p_admin_note is not null and length(trim(p_admin_note)) > 1000 then
    raise exception 'Admin note must be 1000 characters or fewer';
  end if;

  select * into v_refund
    from public.refund_requests
   where id = p_refund_request_id
   for update;
  if not found then raise exception 'Refund request not found'; end if;
  if v_refund.status <> 'approved' then
    raise exception 'Only approved refunds can move to processing';
  end if;

  update public.refund_requests
     set status = 'processing',
         admin_note = coalesce(nullif(trim(p_admin_note), ''), admin_note),
         updated_at = now()
   where id = p_refund_request_id;

  insert into public.refund_events(
    refund_request_id, actor_id, event_type, from_status, to_status, note
  ) values (
    p_refund_request_id, v_actor, 'processing', 'approved', 'processing',
    nullif(trim(p_admin_note), '')
  );
end
$function$;

create or replace function public.admin_complete_refund_request(
  p_refund_request_id uuid,
  p_provider_refund_reference text,
  p_provider_proof_note text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_refund public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_payment public.payment_records%rowtype;
  v_seller record;
  v_clearing uuid;
  v_commission_account uuid;
  v_seller_account uuid;
  v_tx uuid;
  v_original_seller_gross bigint;
  v_original_seller_commission bigint;
  v_prior_seller_refund bigint;
  v_prior_seller_commission bigint;
  v_current_seller_refund bigint;
  v_cumulative_seller_refund bigint;
  v_target_seller_commission bigint;
  v_commission_delta bigint;
  v_total_commission_delta bigint := 0;
  v_total_refunded bigint;
  v_current_total bigint;
  v_original_order_gross bigint;
  v_account_count integer;
  v_expected_accounts integer;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;
  if p_provider_refund_reference is null
     or length(trim(p_provider_refund_reference)) < 4
     or length(trim(p_provider_refund_reference)) > 200
     or p_provider_proof_note is null
     or length(trim(p_provider_proof_note)) < 5
     or length(trim(p_provider_proof_note)) > 1000 then
    raise exception 'External refund reference and proof are required';
  end if;

  -- Lock order first, matching the customer request RPC lock order.
  select o.* into v_order
    from public.orders o
    join public.refund_requests rr on rr.order_id = o.id
   where rr.id = p_refund_request_id
   for update of o;
  if not found then raise exception 'Refund request or order not found'; end if;

  select * into v_refund
    from public.refund_requests
   where id = p_refund_request_id
   for update;
  if not found then raise exception 'Refund request not found'; end if;

  -- Idempotent retry: a completed request can only be replayed with the same
  -- external reference and proof; no second journal is ever posted.
  if v_refund.status = 'completed' then
    if v_refund.provider_refund_reference = trim(p_provider_refund_reference)
       and v_refund.provider_proof_note = trim(p_provider_proof_note) then
      return;
    end if;
    raise exception 'Refund is already completed with different provider details';
  end if;
  if v_refund.status <> 'processing' then
    raise exception 'Only processing refunds can be completed';
  end if;

  -- Refund settlement is maker-checker: the approver cannot record the external payment.
  if v_refund.reviewed_by is null or v_refund.reviewed_by = v_actor then
    raise exception 'A different administrator must complete refund settlement';
  end if;

  select * into v_payment
    from public.payment_records
   where id = v_refund.payment_record_id
     and order_id = v_refund.order_id
   for update;
  if not found or v_payment.status not in ('verified','partially_refunded') then
    raise exception 'Payment is not in a refundable state';
  end if;
  if v_payment.amount_minor <> v_order.total_minor
     or v_payment.currency <> 'BDT'
     or v_order.currency <> 'BDT' then
    raise exception 'Payment and order totals do not reconcile';
  end if;

  -- Recheck the same invariant enforced by payment posting. Refund commission
  -- allocation must never divide by a mismatched or zero order subtotal.
  select coalesce(sum(oi.line_total_minor),0)::bigint
    into v_original_order_gross
    from public.order_items oi
   where oi.order_id = v_order.id;
  if v_original_order_gross <= 0
     or v_original_order_gross <> v_order.subtotal_minor
     or v_order.total_minor <> v_order.subtotal_minor
     or v_order.commission_minor < 0
     or v_order.commission_minor > v_order.subtotal_minor then
    raise exception 'Order lines, subtotal, total, or commission do not reconcile';
  end if;

  -- Friendly duplicate detection; the schema's unique normalized index is the
  -- concurrency-safe final guard if two requests race with the same reference.
  if exists (
    select 1
      from public.refund_requests other_refund
     where other_refund.id <> v_refund.id
       and lower(trim(other_refund.provider_refund_reference))
           = lower(trim(p_provider_refund_reference))
  ) then
    raise exception 'Provider refund reference has already been used';
  end if;

  select coalesce(sum(rl.gross_refund_minor),0)::bigint
    into v_current_total
    from public.refund_request_lines rl
   where rl.refund_request_id = p_refund_request_id;
  if v_current_total <= 0 or v_current_total <> v_refund.amount_minor then
    raise exception 'Refund lines do not reconcile with request amount';
  end if;

  select coalesce(sum(rr.amount_minor),0)::bigint
    into v_total_refunded
    from public.refund_requests rr
   where rr.payment_record_id = v_payment.id
     and rr.status = 'completed';
  if v_total_refunded + v_current_total > v_payment.amount_minor then
    raise exception 'Cumulative completed refunds exceed the original payment';
  end if;

  -- Lock every affected seller liability account in deterministic seller UUID
  -- order. Payout requests lock the same account before reserving funds.
  select count(distinct rl.seller_id)::integer
    into v_expected_accounts
    from public.refund_request_lines rl
   where rl.refund_request_id = p_refund_request_id;

  for v_seller in
    select a.id, a.seller_id
      from public.ledger_accounts a
     where a.seller_id in (
       select distinct rl.seller_id
         from public.refund_request_lines rl
        where rl.refund_request_id = p_refund_request_id
     )
       and a.account_type = 'liability'
       and a.currency = 'BDT'
       and a.is_active = true
     order by a.seller_id
     for update
  loop
    v_account_count := coalesce(v_account_count,0) + 1;
  end loop;

  if coalesce(v_account_count,0) <> v_expected_accounts then
    raise exception 'One or more seller BDT liability accounts are missing';
  end if;

  select id into v_clearing
    from public.ledger_accounts
   where code = '1000' and account_type = 'asset'
     and currency = 'BDT' and is_active = true;
  select id into v_commission_account
    from public.ledger_accounts
   where code = '4000' and account_type = 'income'
     and currency = 'BDT' and is_active = true;
  if v_clearing is null or v_commission_account is null then
    raise exception 'Payment clearing or commission revenue account is missing';
  end if;

  -- Calculate the original seller-level commission allocation using the same
  -- Largest Remainder rule as verified payment posting. No commission rate is
  -- invented: the source is orders.commission_minor.
  for v_seller in
    select rl.seller_id,
           sum(rl.gross_refund_minor)::bigint as current_refund
      from public.refund_request_lines rl
     where rl.refund_request_id = p_refund_request_id
     group by rl.seller_id
     order by rl.seller_id
  loop
    select sum(oi.line_total_minor)::bigint
      into v_original_seller_gross
      from public.order_items oi
     where oi.order_id = v_order.id
       and oi.seller_id = v_seller.seller_id;

    if v_original_seller_gross is null or v_original_seller_gross <= 0 then
      raise exception 'Original seller order gross is invalid';
    end if;

    with seller_gross as (
      select oi.seller_id, sum(oi.line_total_minor)::bigint as gross
        from public.order_items oi
       where oi.order_id = v_order.id
       group by oi.seller_id
    ),
    base_shares as (
      select sg.seller_id, sg.gross,
             floor(v_order.commission_minor::numeric * sg.gross
                   / v_order.subtotal_minor)::bigint as base_commission,
             mod(v_order.commission_minor::numeric * sg.gross,
                 v_order.subtotal_minor::numeric) as remainder_numerator
        from seller_gross sg
    ),
    ranked as (
      select bs.*,
             (v_order.commission_minor
               - sum(bs.base_commission) over ()) as residual_units,
             row_number() over (
               order by bs.remainder_numerator desc, bs.seller_id
             ) as remainder_rank
        from base_shares bs
    )
    select (r.base_commission
            + case when r.remainder_rank <= r.residual_units then 1 else 0 end)::bigint
      into v_original_seller_commission
      from ranked r
     where r.seller_id = v_seller.seller_id;

    select coalesce(sum(rl.gross_refund_minor),0)::bigint,
           coalesce(sum(rl.commission_reversal_minor),0)::bigint
      into v_prior_seller_refund, v_prior_seller_commission
      from public.refund_request_lines rl
      join public.refund_requests rr on rr.id = rl.refund_request_id
     where rr.order_id = v_order.id
       and rr.status = 'completed'
       and rl.seller_id = v_seller.seller_id;

    v_current_seller_refund := v_seller.current_refund;
    v_cumulative_seller_refund := v_prior_seller_refund + v_current_seller_refund;
    if v_cumulative_seller_refund > v_original_seller_gross then
      raise exception 'Cumulative seller refund exceeds original seller gross';
    end if;

    if v_cumulative_seller_refund = v_original_seller_gross then
      v_target_seller_commission := v_original_seller_commission;
    else
      v_target_seller_commission := floor(
        v_original_seller_commission::numeric
        * v_cumulative_seller_refund / v_original_seller_gross
      )::bigint;
    end if;

    v_commission_delta := v_target_seller_commission - v_prior_seller_commission;
    if v_commission_delta < 0 or v_commission_delta > v_current_seller_refund then
      raise exception 'Cumulative commission reversal is inconsistent';
    end if;

    -- Split this seller's incremental commission reversal across this request's
    -- lines by Largest Remainder, deterministic tie-break by order_item_id.
    with current_lines as (
      select rl.id, rl.order_item_id, rl.gross_refund_minor
        from public.refund_request_lines rl
       where rl.refund_request_id = p_refund_request_id
         and rl.seller_id = v_seller.seller_id
    ),
    base as (
      select cl.*,
             floor(v_commission_delta::numeric * cl.gross_refund_minor
                   / v_current_seller_refund)::bigint as base_commission,
             mod(v_commission_delta::numeric * cl.gross_refund_minor,
                 v_current_seller_refund::numeric) as remainder_numerator
        from current_lines cl
    ),
    ranked as (
      select b.*,
             (v_commission_delta - sum(b.base_commission) over ()) as residual_units,
             row_number() over (
               order by b.remainder_numerator desc, b.order_item_id
             ) as remainder_rank
        from base b
    )
    update public.refund_request_lines rl
       set commission_reversal_minor =
             r.base_commission
             + case when r.remainder_rank <= r.residual_units then 1 else 0 end,
           seller_net_refund_minor =
             rl.gross_refund_minor
             - (r.base_commission
                + case when r.remainder_rank <= r.residual_units then 1 else 0 end)
      from ranked r
     where rl.id = r.id;

    v_total_commission_delta := v_total_commission_delta + v_commission_delta;
  end loop;

  -- Ledger: debit seller liabilities (reducing seller payable), debit
  -- commission income (reversing earned commission), credit payment clearing.
  -- All amounts are minor units and the journal is balanced by construction.
  insert into public.ledger_transactions(
    reference_type, reference_id, memo, created_by
  ) values (
    'customer_refund', v_refund.id,
    'Externally completed customer refund ' || trim(p_provider_refund_reference),
    v_actor
  ) returning id into v_tx;

  insert into public.ledger_entries(
    transaction_id, account_id, debit_minor, credit_minor
  )
  select v_tx, a.id, sum(rl.seller_net_refund_minor)::bigint, 0
    from public.refund_request_lines rl
    join public.ledger_accounts a
      on a.seller_id = rl.seller_id
     and a.account_type = 'liability'
     and a.currency = 'BDT'
     and a.is_active = true
   where rl.refund_request_id = p_refund_request_id
   group by a.id
  having sum(rl.seller_net_refund_minor) > 0;

  if v_total_commission_delta > 0 then
    insert into public.ledger_entries(
      transaction_id, account_id, debit_minor, credit_minor
    ) values (v_tx, v_commission_account, v_total_commission_delta, 0);
  end if;

  insert into public.ledger_entries(
    transaction_id, account_id, debit_minor, credit_minor
  ) values (v_tx, v_clearing, 0, v_current_total);

  if not public.ledger_transaction_is_balanced(v_tx) then
    raise exception 'Refund journal is not balanced';
  end if;

  update public.refund_requests
     set status = 'completed',
         provider_refund_reference = trim(p_provider_refund_reference),
         provider_proof_note = trim(p_provider_proof_note),
         completed_by = v_actor,
         completed_at = now(),
         updated_at = now()
   where id = p_refund_request_id;

  insert into public.refund_events(
    refund_request_id, actor_id, event_type, from_status, to_status, note,
    metadata
  ) values (
    p_refund_request_id, v_actor, 'completed', 'processing', 'completed',
    trim(p_provider_proof_note),
    jsonb_build_object(
      'provider_refund_reference', trim(p_provider_refund_reference),
      'amount_minor', v_current_total,
      'commission_reversal_minor', v_total_commission_delta,
      'seller_net_refund_minor', v_current_total - v_total_commission_delta,
      'ledger_transaction_id', v_tx
    )
  );

  select coalesce(sum(rr.amount_minor),0)::bigint
    into v_total_refunded
    from public.refund_requests rr
   where rr.payment_record_id = v_payment.id
     and rr.status = 'completed';

  update public.payment_records
     set status = case
       when v_total_refunded = v_payment.amount_minor then 'refunded'
       when v_total_refunded < v_payment.amount_minor then 'partially_refunded'
       else status
     end
   where id = v_payment.id;
end
$function$;

revoke all on function public.admin_mark_refund_processing(uuid,text) from public, anon;
revoke all on function public.admin_complete_refund_request(uuid,text,text) from public, anon;
grant execute on function public.admin_mark_refund_processing(uuid,text) to authenticated;
grant execute on function public.admin_complete_refund_request(uuid,text,text) to authenticated;

commit;

-- REQUIRED BEFORE APPLYING:
-- 1. Isolated PostgreSQL compile/runtime tests for all dependencies and return types.
-- 2. Test zero commission, 100% commission, multiple sellers, and rounding ties.
-- 3. Test two concurrent completions and payout requests against the same seller.
-- 4. Test full refund after seller payout, then future earnings debt recovery.
-- 5. Test duplicate completion with same and different provider references.
-- 6. Test payment status transitions and no over-refund across concurrent requests.
-- 7. Add line-aware digital entitlement revocation before enabling partial refunds.
-- 8. Validate trigger immutability and audit/event history.
-- 9. Confirm current ledger transaction reference uniqueness/index contract.
