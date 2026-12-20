-- DRAFT ONLY — DO NOT APPLY TO LIVE SUPABASE.
-- Staging project shape verified read-only on 2026-12-21.
-- Requires disposable integration tests before any migration is considered.
-- This replaces public.admin_complete_refund(uuid,text,text,text).

create or replace function public.admin_complete_refund(
  p_refund_id uuid,
  p_provider_reference text,
  p_proof_uri text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_ref public.refunds%rowtype;
  v_payment public.payments%rowtype;
  v_order public.orders%rowtype;
  v_comm public.commissions%rowtype;
  v_target_reverse bigint;
  v_prior_adjustments bigint;
  v_reverse_delta bigint;
  v_entry uuid;
  v_refundable bigint;
  v_approver uuid;
  v_cash uuid;
  v_refund_liability uuid;
  v_comm_expense uuid;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;

  if length(trim(coalesce(p_provider_reference,''))) < 4
     or length(trim(coalesce(p_proof_uri,''))) < 8
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'provider reference, proof and reason required';
  end if;

  -- Lock order: refund -> payment -> order -> commission.
  -- Payment row lock serializes completions for refunds on the same payment.
  select * into v_ref
    from public.refunds
   where id = p_refund_id
   for update;

  if not found or v_ref.status not in ('approved','processing') then
    raise exception 'refund is not ready for provider confirmation';
  end if;

  select reviewer_id into v_approver
    from public.refund_reviews
   where refund_id = v_ref.id
     and decision = 'approved';

  if v_approver is null then
    raise exception 'approved refund review is missing';
  end if;
  if v_approver = auth.uid() then
    raise exception 'refund approver cannot complete provider settlement';
  end if;

  select * into v_payment
    from public.payments
   where id = v_ref.payment_id
   for update;
  if not found then raise exception 'refund payment not found'; end if;

  select * into v_order
    from public.orders
   where id = v_payment.order_id
   for update;
  if not found then raise exception 'refund order not found'; end if;

  select id into v_cash
    from public.ledger_accounts
   where account_code = 'cash_clearing' and is_active;
  select id into v_refund_liability
    from public.ledger_accounts
   where account_code = 'refunds_payable' and is_active;
  select id into v_comm_expense
    from public.ledger_accounts
   where account_code = 'seller_commission_reversal' and is_active;

  if v_cash is null or v_refund_liability is null or v_comm_expense is null then
    raise exception 'ledger accounts are not configured';
  end if;

  -- Customer refund journal: immutable, one entry per refund.
  insert into public.journal_entries(
    idempotency_key, source_type, source_id, description, posted_by
  )
  values (
    'refund:' || p_refund_id::text, 'refund', p_refund_id,
    'Provider-confirmed customer refund', auth.uid()
  )
  on conflict(idempotency_key) do nothing
  returning id into v_entry;

  if v_entry is not null then
    insert into public.journal_lines(
      journal_entry_id, account_id, debit_paisa, credit_paisa
    )
    values
      (v_entry, v_refund_liability, v_ref.amount_paisa, 0),
      (v_entry, v_cash, 0, v_ref.amount_paisa);
  else
    raise exception 'refund journal already exists for a non-completed refund';
  end if;

  if v_order.seller_id is not null then
    select * into v_comm
      from public.commissions
     where order_id = v_order.id
       and seller_id = v_order.seller_id
     for update;

    if found and v_comm.amount_paisa > 0 then
      select coalesce(sum(amount_paisa),0)
        into v_refundable
        from public.refunds
       where payment_id = v_ref.payment_id
         and status = 'completed';

      select coalesce(sum(amount_paisa),0)
        into v_prior_adjustments
        from public.commission_adjustments
       where commission_id = v_comm.id;

      -- Cumulative target protects rounding; only the unposted delta is new.
      v_target_reverse := least(
        v_comm.amount_paisa,
        floor(
          v_comm.amount_paisa::numeric
          * (v_refundable + v_ref.amount_paisa)
          / greatest(v_payment.amount_paisa,1)
        )::bigint
      );

      v_reverse_delta := greatest(v_target_reverse - v_prior_adjustments,0);

      if v_reverse_delta > 0 then
        insert into public.commission_adjustments(
          commission_id, refund_id, amount_paisa, reason
        )
        values (
          v_comm.id, v_ref.id, v_reverse_delta, trim(p_reason)
        );

        insert into public.journal_entries(
          idempotency_key, source_type, source_id, description, posted_by
        )
        values (
          'refund-commission:' || v_ref.id::text,
          'commission_refund', v_ref.id,
          'Commission reversal delta for refund', auth.uid()
        )
        on conflict(idempotency_key) do nothing
        returning id into v_entry;

        if v_entry is null then
          raise exception 'commission reversal journal already exists';
        end if;

        insert into public.journal_lines(
          journal_entry_id, account_id, debit_paisa, credit_paisa
        )
        values
          (v_entry, v_comm_expense, v_reverse_delta, 0),
          (v_entry, v_refund_liability, 0, v_reverse_delta);
      end if;

      if v_refundable + v_ref.amount_paisa >= v_payment.amount_paisa then
        update public.commissions
           set status = 'reversed'
         where id = v_comm.id;
      end if;
    end if;
  end if;

  update public.refunds
     set status = 'completed'
   where id = v_ref.id;

  insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
  values(v_ref.id,'completed',auth.uid(),trim(p_reason))
  on conflict(refund_id,decision) do nothing;

  insert into public.audit_logs(
    actor_id,action,entity_type,entity_id,after_data
  )
  values(
    auth.uid(),'refund.provider_confirmed','refund',v_ref.id,
    jsonb_build_object(
      'provider_reference',p_provider_reference,
      'proof_uri',p_proof_uri,
      'reason',trim(p_reason),
      'commission_reversal_delta',coalesce(v_reverse_delta,0)
    )
  );
end
$function$;

-- Review notes:
-- 1. This enforces a distinct approver/completer and posts only the incremental
--    commission reversal. Both changes are intentionally fail-closed.
-- 2. The seller_commission_reversal/refunds_payable journal is NOT a complete
--    seller-payable lifecycle. Payment approval currently lacks seller-payable
--    recognition; do not enable payouts on the basis of this draft.
-- 3. The customer-refund journal semantics, account mapping, provider proof
--    verification, and already-paid seller clawback policy need owner review.
-- 4. Test with a Staging-shaped disposable database: two sequential partial
--    refunds, full refund, repeated calls, same actor rejected, different
--    actor accepted, parallel refunds serialized, journal balance and rollback.
