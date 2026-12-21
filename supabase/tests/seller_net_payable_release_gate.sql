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

  -- Every approved payment must have the exact original recognition journal:
  -- cash debit = captured gross; seller NET credit = order commission_paisa;
  -- retained-liability credit = gross less seller NET. Check source identity too.
  select count(*) into v_count
    from public.payments p
    join public.orders o on o.id=p.order_id
    left join public.journal_entries je
      on je.idempotency_key='customer-payment:'||p.id::text
    left join public.ledger_accounts cash_la
      on cash_la.account_code='cash_clearing'
     and cash_la.account_type='asset' and cash_la.currency='BDT' and cash_la.is_active
    left join public.ledger_accounts retained_la
      on retained_la.account_code='marketplace_retained_clearing'
     and retained_la.account_type='liability' and retained_la.currency='BDT' and retained_la.is_active
   where p.status='approved'
     and (
       je.id is null
       or je.source_type<>'customer_payment'
       or je.source_id is distinct from p.id
       or cash_la.id is null
       or retained_la.id is null
       or (select coalesce(sum(jl.debit_paisa),0)
             from public.journal_lines jl
            where jl.journal_entry_id=je.id and jl.account_id=cash_la.id) <> p.amount_paisa
       or (select coalesce(sum(jl.credit_paisa),0)
             from public.journal_lines jl
            where jl.journal_entry_id=je.id and jl.account_id=retained_la.id)
          <> p.amount_paisa-case when o.seller_id is null then 0 else coalesce(o.commission_paisa,0) end
       or (o.seller_id is not null and coalesce(o.commission_paisa,0)>0 and
           (select coalesce(sum(jl.credit_paisa),0)
              from public.journal_lines jl
              join public.ledger_accounts seller_la on seller_la.id=jl.account_id
             where jl.journal_entry_id=je.id
               and seller_la.account_code='seller_payable_'||replace(o.seller_id::text,'-','')
               and seller_la.owner_user_id=o.seller_id
               and seller_la.account_type='liability') <> o.commission_paisa)
     );
  if v_count > 0 then
    raise exception 'approved payment journal does not exactly reconcile gross, seller NET and retained clearing';
  end if;

  -- With no completed refunds permitted by this Release Gate, the retained
  -- liability balance must equal the unclassified residual from approved payments.
  if (select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)
        from public.journal_lines jl
        join public.ledger_accounts la on la.id=jl.account_id
       where la.account_code='marketplace_retained_clearing'
         and la.account_type='liability' and la.currency='BDT' and la.is_active)
     <> (select coalesce(sum(
            p.amount_paisa-case when o.seller_id is null then 0 else coalesce(o.commission_paisa,0) end
          ),0)
           from public.payments p
           join public.orders o on o.id=p.order_id
          where p.status='approved') then
    raise exception 'marketplace retained clearing does not reconcile to approved payment residuals';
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

  -- Refund accounting is deliberately not claimed as complete by this draft.
  -- Block release for every completed refund (seller or no-seller) until the
  -- refund journal correctly reverses both Seller NET and retained clearing.
  if exists (select 1 from public.commission_adjustments) then
    raise exception 'seller commission adjustments exist; refund accounting is not release-verified';
  end if;
  if exists (select 1 from public.refunds where status='completed') then
    raise exception 'completed refunds exist; refund accounting is not release-verified';
  end if;

  -- With no refund adjustments, the posted liability must equal approved NET
  -- commissions less completed seller payouts, seller by seller.
  if exists (
    select la.owner_user_id
      from public.ledger_accounts la
      left join public.journal_lines jl on jl.account_id=la.id
      left join lateral (
        select coalesce(sum(c.amount_paisa),0)::bigint as earned
          from public.commissions c
         where c.seller_id=la.owner_user_id and c.status='approved'
      ) e on true
      left join lateral (
        select coalesce(sum(p.amount_paisa),0)::bigint as paid
          from public.payouts p
         where p.seller_id=la.owner_user_id and p.status='paid'
      ) paid on true
     where la.account_type='liability' and la.owner_user_id is not null
       and la.account_code like 'seller_payable_%'
     group by la.owner_user_id,e.earned,paid.paid
    having coalesce(sum(jl.credit_paisa-jl.debit_paisa),0) <> e.earned-paid.paid
  ) then
    raise exception 'seller payable ledger balance does not reconcile to approved net earnings less paid payouts';
  end if;
end;
$$;
