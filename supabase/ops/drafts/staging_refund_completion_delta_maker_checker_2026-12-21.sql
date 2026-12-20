-- Refund completion needs explicit actor/time audit columns; the live
-- Staging schema currently has neither column. This remains draft-only DDL.
alter table public.refunds
  add column if not exists completed_by uuid references auth.users(id),
  add column if not exists completed_at timestamptz;

-- Prerequisite: apply the seller payable account helper from the paired
-- seller-net draft in the same disposable test transaction/environment.

-- DRAFT ONLY: Staging refund completion correction.
-- Apply ONLY to a disposable Staging-shaped PostgreSQL fixture.
-- Never apply to live Supabase without owner approval, backup, and migration review.

-- RLS does not protect TRUNCATE. Strip broad table grants from client roles;
-- authenticated users retain read-only access subject to the existing RLS policies.
-- RLS does not protect TRUNCATE. Remove it globally, plus client-created
-- triggers/references, while preserving other RLS-governed CRUD where required.
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;

-- Financial ledgers are RPC-write-only; client roles receive read-only access.
revoke all on table public.refunds, public.refund_reviews,
  public.affiliate_commissions, public.affiliate_commission_adjustments
from anon, authenticated;
grant select on table public.refunds, public.refund_reviews,
  public.affiliate_commissions, public.affiliate_commission_adjustments
to authenticated;

-- Server-side refund approval; never seed refund_reviews directly in runtime flows.
create or replace function public.admin_review_refund(
  p_refund_id uuid,
  p_decision text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_ref public.refunds%rowtype;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;

  if p_decision is null or p_decision not in ('approved','rejected')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'valid refund decision and reason required';
  end if;

  select * into v_ref
    from public.refunds
   where id=p_refund_id
   for update;

  if not found or v_ref.status <> 'requested' then
    raise exception 'refund is not awaiting review';
  end if;
  if v_ref.requested_by=auth.uid() then
    raise exception 'requester cannot approve own refund';
  end if;

  insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
  values(v_ref.id,p_decision,auth.uid(),trim(p_reason));

  update public.refunds
     set status=p_decision,
         approved_by=case when p_decision='approved' then auth.uid() else null end
   where id=v_ref.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values(
    auth.uid(),'refund.reviewed','refund',v_ref.id,
    jsonb_build_object('decision',p_decision,'reason',trim(p_reason))
  );
end;
$function$;

revoke all on function public.admin_review_refund(uuid,text,text) from public, anon, authenticated;
grant execute on function public.admin_review_refund(uuid,text,text) to authenticated;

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
  v_retained_clearing uuid;
  v_payment_journal uuid;
  v_payment_seller_account uuid;
  v_seller_payable uuid;
  v_expected_retained bigint;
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

  -- The payment row is locked above, serializing all completion attempts for
  -- this payment. Reject zero/negative refunds and cumulative completed refunds
  -- above the original captured payment before creating any journal entries.
  if v_ref.amount_paisa is null or v_ref.amount_paisa <= 0 then
    raise exception 'refund amount must be greater than zero';
  end if;

  select coalesce(sum(amount_paisa),0)
    into v_refundable
    from public.refunds
   where payment_id=v_ref.payment_id and status='completed';

  if v_refundable + v_ref.amount_paisa > v_payment.amount_paisa then
    raise exception 'cumulative completed refunds cannot exceed the captured payment amount';
  end if;

  -- Verify that the original payment recognition journal exists and exactly
  -- represents the captured payment before any refund ledger posting. This is
  -- independent of the still-pending proportional refund allocation decision.
  select id into v_payment_journal
    from public.journal_entries
   where idempotency_key='customer-payment:'||v_payment.id::text
     and source_type='customer_payment'
     and source_id=v_payment.id;

  if v_payment_journal is null then
    raise exception 'original customer payment journal is missing or has mismatched source identity';
  end if;

  if (select coalesce(sum(debit_paisa),0)
        from public.journal_lines
       where journal_entry_id=v_payment_journal) <= 0
     or (select coalesce(sum(debit_paisa),0)
           from public.journal_lines
          where journal_entry_id=v_payment_journal)
        <> (select coalesce(sum(credit_paisa),0)
              from public.journal_lines
             where journal_entry_id=v_payment_journal) then
    raise exception 'original customer payment journal is unbalanced or empty';
  end if;

  -- Require exactly one correctly typed BDT cash, retained-liability and
  -- legacy refund-liability account before evaluating the captured journal.
  if (select count(*) from public.ledger_accounts
       where account_code='cash_clearing' and account_type='asset'
         and currency='BDT' and is_active) <> 1
     or (select count(*) from public.ledger_accounts
       where account_code='marketplace_retained_clearing' and account_type='liability'
         and currency='BDT' and is_active) <> 1 then
    raise exception 'exactly one active BDT cash asset and retained clearing liability account are required';
  end if;

  select id into strict v_cash
    from public.ledger_accounts
   where account_code='cash_clearing' and account_type='asset'
     and currency='BDT' and is_active;

  select id into strict v_retained_clearing
    from public.ledger_accounts
   where account_code='marketplace_retained_clearing' and account_type='liability'
     and currency='BDT' and is_active;

  v_expected_retained := v_payment.amount_paisa
    - case when v_order.seller_id is null
           then 0 else coalesce(v_order.commission_paisa,0) end;

  if (select coalesce(sum(debit_paisa),0)
        from public.journal_lines
       where journal_entry_id=v_payment_journal and account_id=v_cash)
       <> v_payment.amount_paisa
     or (select coalesce(sum(credit_paisa),0)
           from public.journal_lines
          where journal_entry_id=v_payment_journal and account_id=v_retained_clearing)
       <> v_expected_retained then
    raise exception 'original customer payment journal does not reconcile to captured gross and retained residual';
  end if;

  if v_order.seller_id is not null and coalesce(v_order.commission_paisa,0)>0 then
    select id into v_payment_seller_account
      from public.ledger_accounts
     where account_code='seller_payable_'||replace(v_order.seller_id::text,'-','')
       and owner_user_id=v_order.seller_id
       and account_type='liability' and currency='BDT' and is_active;

    if v_payment_seller_account is null
       or (select coalesce(sum(credit_paisa),0)
             from public.journal_lines
            where journal_entry_id=v_payment_journal
              and account_id=v_payment_seller_account) <> v_order.commission_paisa then
      raise exception 'original customer payment journal does not reconcile to seller NET payable';
    end if;
  end if;

  -- Require exactly one correctly typed BDT clearing account for each side.
  -- Account-code uniqueness is expected, but validate the financial contract here
  -- rather than silently accepting an inactive, wrong-currency, or wrong-type row.
  if (select count(*) from public.ledger_accounts
       where account_code='cash_clearing' and account_type='asset'
         and currency='BDT' and is_active) <> 1
     or (select count(*) from public.ledger_accounts
       where account_code='refunds_payable' and account_type='liability'
         and currency='BDT' and is_active) <> 1 then
    raise exception 'exactly one active BDT cash asset and refunds payable liability account are required';
  end if;

  select id into strict v_cash
    from public.ledger_accounts
   where account_code='cash_clearing' and account_type='asset'
     and currency='BDT' and is_active;

  select id into strict v_refund_liability
    from public.ledger_accounts
   where account_code='refunds_payable' and account_type='liability'
     and currency='BDT' and is_active;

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

  if v_order.seller_id is null and coalesce(v_order.commission_paisa,0)<>0 then
    raise exception 'order without a seller cannot carry seller NET payable';
  end if;

  if v_order.seller_id is not null then
    select * into v_comm
      from public.commissions
     where order_id=v_order.id and seller_id=v_order.seller_id
     for update;

    if coalesce(v_order.commission_paisa,0)>0 and not found then
      raise exception 'seller NET commission record is missing for refund';
    end if;
    if found and v_comm.amount_paisa<>v_order.commission_paisa then
      raise exception 'seller commission amount does not match original order NET payable';
    end if;

    if found and v_comm.amount_paisa>0 then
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
        -- Debit the seller's payable liability. If prior payouts already
        -- exhausted the balance, this creates a debit balance (seller debt).
        -- Future NET payable credits offset this balance before new payouts.
        v_seller_payable := public.ensure_seller_payable_account(v_order.seller_id);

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
          (v_entry,v_refund_liability,0,v_reverse_delta);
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
      'seller_payable_debit_paisa',coalesce(v_reverse_delta,0)
    )
  );
end;
$function$;

-- Preserve the narrow execution model; confirm the exact existing grant
-- inventory in the disposable fixture before carrying these statements forward.
revoke all on function public.admin_complete_refund(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.admin_complete_refund(uuid,text,text,text) to authenticated;
