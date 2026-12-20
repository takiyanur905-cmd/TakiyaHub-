-- DRAFT ONLY: Staging payment approval -> seller payable recognition.
-- Apply only after review to a disposable Staging-shaped PostgreSQL fixture.
-- This does not collect money, choose a provider, or transfer a payout.

create or replace function public.admin_review_payment(
  p_payment_id uuid,
  p_decision text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_payment public.payments%rowtype;
  v_order public.orders%rowtype;
  v_comm public.commissions%rowtype;
  v_seller_payable uuid;
  v_seller_commission_expense uuid;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_decision is null or p_decision not in ('approved','rejected')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid review decision';
  end if;

  select * into v_payment
    from public.payments
   where id=p_payment_id
   for update;
  if not found or v_payment.status <> 'submitted' then
    raise exception 'payment is not awaiting review';
  end if;

  select * into v_order
    from public.orders
   where id=v_payment.order_id
   for update;
  if not found then
    raise exception 'payment order not found';
  end if;
  if v_order.customer_id=auth.uid() then
    raise exception 'reviewer cannot review own order payment';
  end if;
  if v_order.status not in ('pending','awaiting_payment') then
    raise exception 'order state does not allow payment review';
  end if;
  if p_decision='approved' and v_payment.amount_paisa<>v_order.total_paisa then
    raise exception 'payment amount does not match order total';
  end if;
  if p_decision='approved'
     and nullif(trim(coalesce(v_payment.evidence_uri,'')),'') is null then
    raise exception 'payment evidence is required before approval';
  end if;
  if v_order.currency <> 'BDT' then
    raise exception 'only BDT payment approval is supported by this ledger draft';
  end if;
  if v_order.total_paisa <= 0 or v_payment.amount_paisa <= 0 then
    raise exception 'payment and order totals must be positive';
  end if;
  if v_order.commission_paisa < 0 then
    raise exception 'seller earning amount cannot be negative';
  end if;
  if v_order.commission_paisa > v_order.total_paisa then
    raise exception 'seller earning amount cannot exceed the order total';
  end if;
  if v_order.seller_id is null and v_order.commission_paisa <> 0 then
    raise exception 'seller earning amount requires an assigned seller';
  end if;

  update public.payments
     set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now()
   where id=p_payment_id;

  if p_decision='approved' then
    update public.orders
       set status='paid',updated_at=now()
     where id=v_order.id;

    if v_order.seller_id is not null and v_order.commission_paisa>0 then
      -- This schema's commission amount is the seller earning used by
      -- request_seller_payout and seller_commission_statement.
      insert into public.commissions(order_id,seller_id,amount_paisa,rate_bps,status)
      values(v_order.id,v_order.seller_id,v_order.commission_paisa,null,'approved')
      on conflict(order_id,seller_id) do nothing;

      select * into v_comm
        from public.commissions
       where order_id=v_order.id and seller_id=v_order.seller_id
       for update;
      if not found or v_comm.amount_paisa<>v_order.commission_paisa
         or v_comm.status<>'approved' then
        raise exception 'existing seller earning record conflicts with approved payment';
      end if;

      -- One stable seller-specific liability account; never silently adopt
      -- an account whose owner, type, currency, or active state differs.
      insert into public.ledger_accounts(
        account_code,account_name,account_type,owner_user_id,currency,is_active
      ) values (
        'seller-payable:'||v_order.seller_id::text,
        'Seller payable - '||v_order.seller_id::text,
        'liability',v_order.seller_id,'BDT',true
      ) on conflict(account_code) do nothing;

      select id into v_seller_payable
        from public.ledger_accounts
       where account_code='seller-payable:'||v_order.seller_id::text
         and owner_user_id=v_order.seller_id
         and account_type='liability'
         and currency='BDT'
         and is_active
       for update;
      if v_seller_payable is null then
        raise exception 'seller payable ledger account is missing or incompatible';
      end if;

      select id into v_seller_commission_expense
        from public.ledger_accounts
       where account_code='seller_commission_reversal'
         and account_type='expense'
         and currency='BDT'
         and is_active;
      if v_seller_commission_expense is null then
        raise exception 'BDT seller commission expense ledger account is missing';
      end if;

      -- Recognize the seller's earned commission as an expense and payable.
      -- Refund reversals credit this expense while debiting the seller liability.
      -- The idempotency key ties one earning journal to one commission row.
      perform public.post_journal_entry(
        'seller-earning:'||v_comm.id::text,
        'seller_earning',v_comm.id,
        'Seller earning recognized from approved payment for order '||v_order.id::text,
        jsonb_build_array(
          jsonb_build_object('account_id',v_seller_commission_expense,
                             'debit_paisa',v_comm.amount_paisa,'credit_paisa',0),
          jsonb_build_object('account_id',v_seller_payable,
                             'debit_paisa',0,'credit_paisa',v_comm.amount_paisa)
        )
      );
    end if;
  end if;

  insert into public.payment_reviews(payment_id,decision,reviewer_id,reason)
  values(p_payment_id,p_decision,auth.uid(),trim(p_reason));
end;
$function$;

revoke all on function public.admin_review_payment(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.admin_review_payment(uuid,text,text)
  to authenticated;
