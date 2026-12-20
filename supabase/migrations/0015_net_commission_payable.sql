-- Correct seller payable calculation after partial/full refund commission adjustments.
-- Payout reservation remains serialized by the seller_profiles row lock and idempotency advisory lock.
begin;

create or replace function public.request_seller_payout(
  p_amount_paisa bigint,
  p_method text,
  p_destination_masked text,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
  v_available bigint;
  v_adjustments bigint;
  v_reserved bigint;
  v_seller_status text;
  v_existing public.payouts%rowtype;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_amount_paisa is null or p_amount_paisa <= 0
     or length(trim(coalesce(p_method,''))) < 2
     or length(trim(coalesce(p_destination_masked,''))) < 4
     or length(trim(coalesce(p_idempotency_key,''))) < 12
     or length(trim(p_idempotency_key)) > 128 then
    raise exception 'invalid payout request';
  end if;

  perform pg_advisory_xact_lock(hashtext('takiya-payout-key'), hashtext(p_idempotency_key));

  select * into v_existing
    from public.payouts
   where idempotency_key = trim(p_idempotency_key)
   for update;

  if found then
    if v_existing.seller_id <> auth.uid()
       or v_existing.amount_paisa <> p_amount_paisa
       or v_existing.method <> trim(p_method)
       or v_existing.destination_masked <> trim(p_destination_masked) then
      raise exception 'idempotency key already used for a different request';
    end if;
    return v_existing.id;
  end if;

  -- This per-seller lock serializes distinct simultaneous payout requests.
  select verification_status into v_seller_status
    from public.seller_profiles
   where user_id = auth.uid()
   for update;
  if coalesce(v_seller_status,'') <> 'approved' then
    raise exception 'seller verification required';
  end if;

  select coalesce(sum(amount_paisa),0) into v_available
    from public.commissions
   where seller_id = auth.uid() and status = 'approved';

  -- Partial refunds reduce payable commission even while the base commission
  -- remains in approved state. Fully reversed commissions are already excluded above.
  select coalesce(sum(ca.amount_paisa),0) into v_adjustments
    from public.commission_adjustments ca
    join public.commissions c on c.id = ca.commission_id
   where c.seller_id = auth.uid() and c.status = 'approved';

  select coalesce(sum(amount_paisa),0) into v_reserved
    from public.payouts
   where seller_id = auth.uid()
     and status in ('requested','under_review','approved','processing','paid');

  v_available := greatest(v_available - v_adjustments, 0);

  if p_amount_paisa > v_available - v_reserved then
    raise exception 'payout exceeds available approved earnings';
  end if;

  insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
  values(auth.uid(),trim(p_idempotency_key),p_amount_paisa,trim(p_method),trim(p_destination_masked))
  returning id into v_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values(auth.uid(),'seller.payout.requested','payout',v_id,
         jsonb_build_object('amount_paisa',p_amount_paisa,'net_available_paisa',v_available-v_reserved));

  return v_id;
end;
$$;

revoke all on function public.request_seller_payout(bigint,text,text,text) from public, anon;
grant execute on function public.request_seller_payout(bigint,text,text,text) to authenticated;

create or replace function public.admin_finance_reconciliation()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v jsonb;
begin
  if auth.uid() is null
     or not public.has_any_role(array['super_admin','finance_admin','analyst']) then
    raise exception 'finance administrator required';
  end if;

  select jsonb_build_object(
    'generated_at', now(),
    'payments', jsonb_build_object(
      'submitted_count', (select count(*) from public.payments where status='submitted'),
      'approved_total_paisa', (select coalesce(sum(amount_paisa),0) from public.payments where status='approved')
    ),
    'refunds', jsonb_build_object(
      'open_count', (select count(*) from public.refunds where status in ('requested','approved','processing')),
      'completed_total_paisa', (select coalesce(sum(amount_paisa),0) from public.refunds where status='completed')
    ),
    'commissions', jsonb_build_object(
      'pending_count', (select count(*) from public.commissions where status='pending'),
      'approved_gross_paisa', (select coalesce(sum(amount_paisa),0) from public.commissions where status='approved'),
      'adjustments_paisa', (select coalesce(sum(amount_paisa),0) from public.commission_adjustments),
      'approved_net_paisa', greatest(
        (select coalesce(sum(amount_paisa),0) from public.commissions where status='approved')
        - (select coalesce(sum(ca.amount_paisa),0) from public.commission_adjustments ca
           join public.commissions c on c.id=ca.commission_id where c.status='approved'), 0
      ),
      'paid_total_paisa', (select coalesce(sum(amount_paisa),0) from public.commissions where status='paid')
    ),
    'payouts', jsonb_build_object(
      'open_count', (select count(*) from public.payouts where status in ('requested','under_review','approved','processing')),
      'paid_total_paisa', (select coalesce(sum(amount_paisa),0) from public.payouts where status='paid')
    ),
    'commission_mismatches', (select count(*) from public.commissions c join public.orders o on o.id=c.order_id
      where c.seller_id<>o.seller_id or c.amount_paisa<>o.commission_paisa),
    'unbalanced_journals', (select count(*) from (
      select je.id from public.journal_entries je
      left join public.journal_lines jl on jl.journal_entry_id=je.id
      group by je.id
      having count(jl.id)<2 or coalesce(sum(jl.debit_paisa),0)<>coalesce(sum(jl.credit_paisa),0)
    ) x)
  ) into v;

  return v;
end;
$$;

revoke all on function public.admin_finance_reconciliation() from public, anon;
grant execute on function public.admin_finance_reconciliation() to authenticated;

commit;
