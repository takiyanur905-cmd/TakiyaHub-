-- DRAFT ONLY: Staging refund completion correction.
-- Apply ONLY to a disposable Staging-shaped PostgreSQL fixture.
-- Never apply to live Supabase without owner approval, backup, and migration review.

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
  v_reverse_delta bigint;
  v_target_reverse bigint;
  v_prior_adjustments bigint;
  v_entry uuid;
  v_refundable bigint;
  v_approver uuid;
  v_cash uuid;
  v_refund_liability uuid;
  v_comm_expense uuid;
  v_seller_payable uuid;
  v_seller_available bigint;
  v_seller_reserved bigint;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;

  if length(trim(coalesce(p_provider_reference,''))) < 4
     or length(trim(coalesce(p_proof_uri,''))) < 8
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'provider reference, proof and reason required';
  end if;

  select * into v_ref
    from public.refunds
   where id=p_refund_id
   for update;

  if not found or v_ref.status not in ('approved','processing') then
    raise exception 'refund is not ready for provider confirmation';
  end if;

  -- Maker-checker: the finance admin who approved this refund cannot
  -- be the actor who confirms provider completion.
  select reviewer_id into v_approver
    from public.refund_reviews
   where refund_id=v_ref.id and decision='approved'
   for update;

  if v_approver is null then
    raise exception 'refund approval record is missing';
  end if;
  if v_approver=auth.uid() then
    raise exception 'a different finance administrator must complete the refund';
  end if;

  -- Serialize all refunds for this payment before calculating cumulative
  -- completed refunds and commission adjustments.
  select * into v_payment
    from public.payments
   where id=v_ref.payment_id
   for update;

  if not found or v_payment.amount_paisa <= 0 then
    raise exception 'refund payment is missing or invalid';
  end if;

  select * into v_order
    from public.orders
   where id=v_payment.order_id
   for update;

  if not found then
    raise exception 'refund order is missing';
  end if;

  select id into v_cash
    from public.ledger_accounts
   where account_code='cash_clearing' and is_active;

  select id into v_refund_liability
    from public.ledger_accounts
   where account_code='refunds_payable' and is_active;

  select id into v_comm_expense
    from public.ledger_accounts
   where account_code='seller_commission_reversal' and is_active;

  if v_cash is null or v_refund_liability is null or v_comm_expense is null then
    raise exception 'ledger accounts are not configured';
  end if;

  -- Customer refund journal, idempotent by refund ID.
  insert into public.journal_entries(
    idempotency_key,source_type,source_id,description,posted_by
  )
  values(
    'refund:'||p_refund_id::text,'refund',p_refund_id,
    'Provider-confirmed customer refund',auth.uid()
  )
  on conflict(idempotency_key) do nothing
  returning id into v_entry;

  if v_entry is not null then
    insert into public.journal_lines(
      journal_entry_id,account_id,debit_paisa,credit_paisa
    )
    values
      (v_entry,v_refund_liability,v_ref.amount_paisa,0),
      (v_entry,v_cash,0,v_ref.amount_paisa);
  else
    raise exception 'refund journal already exists; manual reconciliation required';
  end if;

  if v_order.seller_id is not null then
    select * into v_comm
      from public.commissions
     where order_id=v_order.id and seller_id=v_order.seller_id
     for update;

    if found and v_comm.amount_paisa>0 then
      select coalesce(sum(amount_paisa),0)
        into v_refundable
        from public.refunds
       where payment_id=v_ref.payment_id and status='completed';

      select coalesce(sum(amount_paisa),0)
        into v_prior_adjustments
        from public.commission_adjustments
       where commission_id=v_comm.id;

      v_target_reverse := least(
        v_comm.amount_paisa,
        floor(
          v_comm.amount_paisa::numeric
          * (v_refundable+v_ref.amount_paisa)
          / greatest(v_payment.amount_paisa,1)
        )::bigint
      );

      -- Only post the difference between the new cumulative target and
      -- adjustments already recorded for earlier completed refunds.
      v_reverse_delta := greatest(v_target_reverse-v_prior_adjustments,0);

      if v_reverse_delta>0 then
        -- Reduce the same seller liability that payout settlement consumes.
        -- Serialize against concurrent payouts. A completed payout may
        -- already have reduced this liability below zero; the approved policy
        -- permits that debt and recovers it from future seller NET credits.
        -- Only amounts reserved by still-pending payouts must remain protected.
        select id into v_seller_payable
          from public.ledger_accounts
         where owner_user_id=v_comm.seller_id
           and account_code='seller-payable:'||v_comm.seller_id::text
           and account_type='liability'
           and currency='BDT'
           and is_active
         for update;
        if v_seller_payable is null then
          raise exception 'seller payable ledger account is missing for refund reversal';
        end if;

        select coalesce(sum(credit_paisa-debit_paisa),0)::bigint
          into v_seller_available
          from public.journal_lines
         where account_id=v_seller_payable;
        -- Do not consume earnings already reserved by open payout requests.
        select coalesce(sum(amount_paisa),0)::bigint
          into v_seller_reserved
          from public.payouts
         where seller_id=v_comm.seller_id
           and status in ('requested','under_review','approved','processing');
        if v_seller_reserved > 0
           and v_seller_available-v_seller_reserved < v_reverse_delta then
          raise exception 'seller payable balance is reserved for pending payouts';
        end if;

        insert into public.commission_adjustments(
          commission_id,refund_id,amount_paisa,reason
        )
        values(
          v_comm.id,v_ref.id,v_reverse_delta,trim(p_reason)
        );

        insert into public.journal_entries(
          idempotency_key,source_type,source_id,description,posted_by
        )
        values(
          'refund-commission:'||v_ref.id::text,'commission_refund',
          v_ref.id,'Commission reversal for refund',auth.uid()
        )
        returning id into v_entry;

        insert into public.journal_lines(
          journal_entry_id,account_id,debit_paisa,credit_paisa
        )
        values
          (v_entry,v_seller_payable,v_reverse_delta,0),
          (v_entry,v_comm_expense,0,v_reverse_delta);
      end if;

      if v_refundable+v_ref.amount_paisa>=v_payment.amount_paisa then
        update public.commissions
           set status='reversed'
         where id=v_comm.id;
      end if;
    end if;
  end if;

  update public.refunds
     set status='completed',
         completed_by=auth.uid(),
         completed_at=now()
   where id=v_ref.id;

  insert into public.refund_reviews(
    refund_id,decision,reviewer_id,reason
  )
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
      'commission_reversal_delta_paisa',coalesce(v_reverse_delta,0)
    )
  );
end
$function$;

-- Preserve the narrow execution model; confirm the exact existing grant
-- inventory in the disposable fixture before carrying these statements forward.
revoke all on function public.admin_complete_refund(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.admin_complete_refund(uuid,text,text,text) to authenticated;
