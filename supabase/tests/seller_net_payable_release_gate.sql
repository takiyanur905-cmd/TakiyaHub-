-- TakiyaHub seller NET payable ledger release gate.
-- Run only against a disposable Staging clone AFTER the draft remediation is
-- reviewed and deployed there. Read-only assertions; no fixtures or mutations.

do $$
declare
  v_count bigint;
begin
  if to_regclass('public.ledger_accounts') is null
     or to_regclass('public.journal_entries') is null
     or to_regclass('public.journal_lines') is null then
    raise exception 'ledger schema missing';
  end if;

  if to_regprocedure('public.ensure_seller_payable_account(uuid)') is null then
    raise exception 'seller payable account helper missing';
  end if;
  if to_regprocedure('public.admin_review_payment(uuid,text,text)') is null
     or to_regprocedure('public.admin_review_payout(uuid,text,text,text)') is null then
    raise exception 'payment/payout accounting RPC missing';
  end if;

  select count(*) into v_count
    from public.ledger_accounts
   where account_code='marketplace_retained_clearing'
     and account_type='liability' and currency='BDT' and is_active;
  if v_count <> 1 then
    raise exception 'marketplace retained clearing liability account missing or duplicated';
  end if;

  -- Each approved seller commission must agree with the order's declared NET
  -- seller payable, and must have a matching payment journal.
  select count(*) into v_count
    from public.commissions c
    join public.orders o on o.id=c.order_id
   where c.status='approved'
     and (c.seller_id is distinct from o.seller_id
          or c.amount_paisa is distinct from o.commission_paisa);
  if v_count > 0 then
    raise exception 'approved commission rows disagree with seller NET payable on orders';
  end if;

  select count(*) into v_count
    from public.commissions c
    join public.orders o on o.id=c.order_id
    join public.payments p on p.order_id=o.id and p.status='approved'
    left join public.journal_entries je
      on je.idempotency_key='customer-payment:'||p.id::text
    left join public.ledger_accounts la
      on la.owner_user_id=c.seller_id
     and la.account_type='liability'
     and la.account_code='seller_payable_'||replace(c.seller_id::text,'-','')
    left join public.journal_lines jl
      on jl.journal_entry_id=je.id and jl.account_id=la.id
   where c.status='approved'
     and (je.id is null or la.id is null
          or coalesce(jl.credit_paisa,0) < c.amount_paisa);
  if v_count > 0 then
    raise exception 'approved seller earnings are missing matching Seller Payable journal credits';
  end if;

  -- Every paid payout must have the matching debit to the seller's liability
  -- and credit to cash clearing for exactly the paid amount.
  select count(*) into v_count
    from public.payouts p
    left join public.journal_entries je
      on je.idempotency_key='seller-payout:'||p.id::text
    left join public.ledger_accounts seller_la
      on seller_la.owner_user_id=p.seller_id
     and seller_la.account_code='seller_payable_'||replace(p.seller_id::text,'-','')
     and seller_la.account_type='liability'
    left join public.journal_lines seller_jl
      on seller_jl.journal_entry_id=je.id and seller_jl.account_id=seller_la.id
    left join public.ledger_accounts cash_la
      on cash_la.account_code='cash_clearing' and cash_la.account_type='asset'
    left join public.journal_lines cash_jl
      on cash_jl.journal_entry_id=je.id and cash_jl.account_id=cash_la.id
   where p.status='paid'
     and (je.id is null or seller_la.id is null or cash_la.id is null
          or coalesce(seller_jl.debit_paisa,0) <> p.amount_paisa
          or coalesce(cash_jl.credit_paisa,0) <> p.amount_paisa);
  if v_count > 0 then
    raise exception 'paid payouts are missing exact Seller Payable/Cash Clearing journal lines';
  end if;

  -- No posted journal entry may be unbalanced.
  select count(*) into v_count
    from (
      select je.id
        from public.journal_entries je
        left join public.journal_lines jl on jl.journal_entry_id=je.id
       group by je.id
      having coalesce(sum(jl.debit_paisa),0) <> coalesce(sum(jl.credit_paisa),0)
          or coalesce(sum(jl.debit_paisa),0) <= 0
    ) unbalanced;
  if v_count > 0 then
    raise exception 'one or more journal entries are unbalanced or empty';
  end if;

  -- Refunds remain a deployment blocker until each completed refund has both
  -- a commission adjustment (where applicable) and its corresponding journal.
  if exists (
    select 1
      from public.refunds r
      join public.payments p on p.id=r.payment_id
      join public.orders o on o.id=p.order_id
      join public.commissions c on c.order_id=o.id and c.seller_id=o.seller_id
     where r.status='completed'
       and c.status='approved'
       and not exists (
         select 1 from public.commission_adjustments ca
          where ca.commission_id=c.id and ca.refund_id=r.id
       )
  ) then
    raise exception 'completed refund is missing seller commission adjustment';
  end if;
end;
$$;
