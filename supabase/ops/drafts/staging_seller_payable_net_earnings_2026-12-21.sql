-- TakiyaHub Staging seller-net payable accounting remediation.
-- DRAFT ONLY: branch review artifact. Do NOT apply to Staging or Production yet.
-- Accounting decision: orders.commission_paisa is the seller's NET payable
-- after marketplace fees. It is not the marketplace's fee income.
--
-- On approved customer payment:
--   DR cash_clearing                         = order.total_paisa
--   CR seller_payable:<seller UUID>          = order.commission_paisa (net)
--   CR marketplace_retained_clearing         = total - seller net
-- The residual is deliberately a LIABILITY holding account, not revenue,
-- until the marketplace fee/tax/shipping breakdown is explicitly defined.
--
-- On externally confirmed seller payout:
--   DR seller_payable:<seller UUID>
--   CR cash_clearing
-- This records an already-executed external transfer; it does not send money.
--
-- Refund/commission-adjustment posting is paired with the separate refund
-- draft, which debits Seller Payable and carries any debit balance into future
-- NET earnings. Both drafts and their integrated tests are release blockers.

begin;

-- 1) Dedicated balancing account for the marketplace-retained amount.
insert into public.ledger_accounts(account_code,account_name,account_type,owner_user_id,currency,is_active)
values ('marketplace_retained_clearing',
        'Marketplace Retained Amount - Pending Classification',
        'liability',null,'BDT',true)
on conflict (account_code) do update
set account_name=excluded.account_name,
    account_type=excluded.account_type,
    is_active=true
where public.ledger_accounts.account_type='liability';

-- 2) Ensure each seller has a dedicated payable liability account.
create or replace function public.ensure_seller_payable_account(p_seller_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_account_id uuid;
  v_code text;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_seller_id is null then
    raise exception 'seller id is required';
  end if;

  v_code := 'seller_payable_' || replace(p_seller_id::text,'-','');
  insert into public.ledger_accounts(
    account_code,account_name,account_type,owner_user_id,currency,is_active
  )
  values (
    v_code,'Seller Payable - ' || p_seller_id::text,
    'liability',p_seller_id,'BDT',true
  )
  on conflict (account_code) do update
    set is_active=true
    where public.ledger_accounts.account_type='liability'
      and public.ledger_accounts.owner_user_id=p_seller_id
      and public.ledger_accounts.currency='BDT'
  returning id into v_account_id;

  if v_account_id is null then
    select id into v_account_id from public.ledger_accounts
     where account_code=v_code and account_type='liability'
       and owner_user_id=p_seller_id and currency='BDT' and is_active
     for update;
  end if;
  if v_account_id is null then
    raise exception 'seller payable account code is occupied by an incompatible account';
  end if;
  return v_account_id;
end;
$$;
revoke all on function public.ensure_seller_payable_account(uuid) from public,anon,authenticated;
grant execute on function public.ensure_seller_payable_account(uuid) to authenticated;

-- 3) Payment approval posts the seller's NET payable exactly once.
create or replace function public.admin_review_payment(
  p_payment_id uuid,
  p_decision text,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.payments%rowtype;
  v_order public.orders%rowtype;
  v_seller_account uuid;
  v_existing_commission public.commissions%rowtype;
  v_cash_account uuid;
  v_retained_account uuid;
  v_lines jsonb;
  v_journal_entry uuid;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_decision is null or p_decision not in ('approved','rejected')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid review decision';
  end if;

  select * into v_payment from public.payments
   where id=p_payment_id for update;
  if not found or v_payment.status <> 'submitted' then
    raise exception 'payment is not awaiting review';
  end if;

  select * into v_order from public.orders
   where id=v_payment.order_id for update;
  if not found then raise exception 'payment order not found'; end if;
  if v_order.customer_id=auth.uid() then
    raise exception 'reviewer cannot review own order payment';
  end if;
  if v_order.status not in ('pending','awaiting_payment') then
    raise exception 'order state does not allow payment review';
  end if;
  if p_decision='approved' then
    if v_payment.amount_paisa <> v_order.total_paisa then
      raise exception 'payment amount does not match order total';
    end if;
    if nullif(trim(coalesce(v_payment.evidence_uri,'')),'') is null then
      raise exception 'payment evidence is required before approval';
    end if;
    if v_order.seller_id is not null and
       (v_order.commission_paisa < 0 or v_order.commission_paisa > v_order.total_paisa) then
      raise exception 'seller net payable must be between zero and the captured order total';
    end if;
  end if;

  update public.payments
     set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now()
   where id=p_payment_id;

  if p_decision='approved' then
    update public.orders set status='paid',updated_at=now()
     where id=v_order.id;

    select id into v_cash_account from public.ledger_accounts
     where account_code='cash_clearing' and account_type='asset'
       and currency='BDT' and is_active;
    select id into v_retained_account from public.ledger_accounts
     where account_code='marketplace_retained_clearing'
       and account_type='liability' and currency='BDT' and is_active;
    if v_cash_account is null or v_retained_account is null then
      raise exception 'cash clearing or retained clearing account is missing';
    end if;

    if v_order.seller_id is not null then
      v_seller_account := public.ensure_seller_payable_account(v_order.seller_id);
      if v_order.commission_paisa > 0 then
        insert into public.commissions(order_id,seller_id,amount_paisa,rate_bps,status)
        values(v_order.id,v_order.seller_id,v_order.commission_paisa,null,'approved')
        on conflict(order_id,seller_id) do nothing;
        select * into v_existing_commission from public.commissions
         where order_id=v_order.id and seller_id=v_order.seller_id for update;
        if not found or v_existing_commission.amount_paisa<>v_order.commission_paisa
           or v_existing_commission.status<>'approved' then
          raise exception 'existing seller commission does not match approved order net payable';
        end if;
      end if;
      v_lines := jsonb_build_array(
        jsonb_build_object('account_id',v_cash_account,'debit_paisa',v_order.total_paisa,'credit_paisa',0)
      );
      if v_order.commission_paisa > 0 then
        v_lines := v_lines || jsonb_build_array(
          jsonb_build_object('account_id',v_seller_account,'debit_paisa',0,
                             'credit_paisa',v_order.commission_paisa)
        );
      end if;
      if v_order.total_paisa-v_order.commission_paisa > 0 then
        v_lines := v_lines || jsonb_build_array(
          jsonb_build_object('account_id',v_retained_account,'debit_paisa',0,
                             'credit_paisa',v_order.total_paisa-v_order.commission_paisa)
        );
      end if;
    else
      -- No seller: the captured amount remains in the unclassified holding account.
      v_lines := jsonb_build_array(
        jsonb_build_object('account_id',v_cash_account,'debit_paisa',v_order.total_paisa,'credit_paisa',0),
        jsonb_build_object('account_id',v_retained_account,'debit_paisa',0,'credit_paisa',v_order.total_paisa)
      );
    end if;

    -- Do not treat a stale/orphan journal key as proof that this payment
    -- recognition posted its own balanced entry.
    insert into public.journal_entries(
      idempotency_key,source_type,source_id,description,posted_by
    ) values (
      'customer-payment:' || v_payment.id::text,
      'customer_payment',v_payment.id,
      'Approved customer payment; seller amount is NET payable',
      auth.uid()
    )
    on conflict(idempotency_key) do nothing
    returning id into v_journal_entry;
    if v_journal_entry is null then
      raise exception 'customer payment journal idempotency key already exists; manual reconciliation required';
    end if;
    insert into public.journal_lines(
      journal_entry_id,account_id,debit_paisa,credit_paisa
    )
    select v_journal_entry,
           (x->>'account_id')::uuid,
           coalesce((x->>'debit_paisa')::bigint,0),
           coalesce((x->>'credit_paisa')::bigint,0)
      from jsonb_array_elements(v_lines) x;
  end if;

  insert into public.payment_reviews(payment_id,decision,reviewer_id,reason)
  values(p_payment_id,p_decision,auth.uid(),trim(p_reason));
end;
$$;
revoke all on function public.admin_review_payment(uuid,text,text) from public,anon;
grant execute on function public.admin_review_payment(uuid,text,text) to authenticated;

-- 3b) Payout requests use the posted Seller Payable ledger balance.
-- This carries a debit balance (refund debt after prior withdrawal) forward:
-- future payment credits first offset that debt. Paid payouts are NOT subtracted
-- again because their journal already debited Seller Payable. Only open requests
-- reserve funds.
create or replace function public.request_seller_payout(
  p_amount_paisa bigint,
  p_method text,
  p_destination_masked text,
  p_idempotency_key text
) returns uuid
language plpgsql
security definer
set search_path = '', 'pg_temp'
as $payout$
declare
  v_id uuid;
  v_existing public.payouts%rowtype;
  v_seller_status text;
  v_seller_account uuid;
  v_available bigint;
  v_reserved bigint;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_amount_paisa is null or p_amount_paisa<=0
     or length(trim(coalesce(p_method,'')))<2
     or length(trim(coalesce(p_destination_masked,'')))<4
     or length(trim(coalesce(p_idempotency_key,'')))<12
     or length(trim(p_idempotency_key))>128 then
    raise exception 'invalid payout request';
  end if;

  -- Normalize before locking so whitespace variants of one idempotency key serialize together.
  perform pg_advisory_xact_lock(hashtext('takiya-payout-key'),hashtext(trim(p_idempotency_key)));
  select * into v_existing from public.payouts
   where idempotency_key=trim(p_idempotency_key) for update;
  if found then
    if v_existing.seller_id<>auth.uid()
       or v_existing.amount_paisa<>p_amount_paisa
       or v_existing.method<>trim(p_method)
       or v_existing.destination_masked<>trim(p_destination_masked) then
      raise exception 'idempotency key already used for a different request';
    end if;
    return v_existing.id;
  end if;

  select verification_status into v_seller_status
    from public.seller_profiles where user_id=auth.uid() for update;
  if coalesce(v_seller_status,'')<>'approved' then
    raise exception 'seller verification required';
  end if;

  select id into v_seller_account from public.ledger_accounts
   where account_code='seller_payable_'||replace(auth.uid()::text,'-','')
     and owner_user_id=auth.uid() and account_type='liability'
     and currency='BDT' and is_active for update;
  if v_seller_account is null then
    raise exception 'seller has no posted payable balance';
  end if;

  select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint
    into v_available from public.journal_lines jl
   where jl.account_id=v_seller_account;

  select coalesce(sum(amount_paisa),0)::bigint into v_reserved
    from public.payouts
   where seller_id=auth.uid()
     and status in ('requested','under_review','approved','processing');

  if p_amount_paisa>greatest(v_available-v_reserved,0) then
    raise exception 'payout exceeds available net seller payable after refunds and reservations';
  end if;

  insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
  values(auth.uid(),trim(p_idempotency_key),p_amount_paisa,trim(p_method),trim(p_destination_masked))
  returning id into v_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values(auth.uid(),'seller.payout.requested','payout',v_id,
    jsonb_build_object('amount_paisa',p_amount_paisa,
      'ledger_available_paisa',v_available,'reserved_paisa',v_reserved));
  return v_id;
end;
$payout$;
revoke all on function public.request_seller_payout(bigint,text,text,text) from public,anon;
grant execute on function public.request_seller_payout(bigint,text,text,text) to authenticated;

-- 4) A payout cannot be marked paid unless the seller's posted payable balance
-- covers it. Journal and status update are atomic in this transaction.
alter table public.payouts
  add column if not exists approved_by uuid references auth.users(id),
  add column if not exists approved_at timestamptz,
  add column if not exists paid_by uuid references auth.users(id),
  add column if not exists rejected_by uuid references auth.users(id),
  add column if not exists rejected_at timestamptz,
  add column if not exists rejection_reason text;

create or replace function public.admin_review_payout(
  p_payout_id uuid,
  p_decision text,
  p_reason text,
  p_proof_uri text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.payouts%rowtype;
  v_actor uuid := auth.uid();
  v_seller_account uuid;
  v_cash_account uuid;
  v_balance bigint;
  v_journal_entry uuid;
begin
  if v_actor is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_decision is null or p_decision not in ('approved','rejected','paid')
     or length(trim(coalesce(p_reason,'')))<5 then
    raise exception 'invalid payout decision';
  end if;

  select * into v from public.payouts where id=p_payout_id for update;
  if not found or v.status not in ('requested','under_review','approved','processing') then
    raise exception 'payout is not reviewable';
  end if;
  if v.seller_id=v_actor then raise exception 'seller cannot review own payout'; end if;

  if p_decision='approved' then
    if v.status not in ('requested','under_review') then
      raise exception 'only requested payouts can be approved';
    end if;
    update public.payouts set status='approved',reviewed_by=v_actor,reviewed_at=now(),
      approved_by=v_actor,approved_at=now() where id=p_payout_id;

  elsif p_decision='rejected' then
    if v.status not in ('requested','under_review') then
      raise exception 'only requested payouts can be rejected';
    end if;
    update public.payouts set status='rejected',reviewed_by=v_actor,reviewed_at=now(),
      rejected_by=v_actor,rejected_at=now(),rejection_reason=trim(p_reason)
     where id=p_payout_id;

  else
    if v.status not in ('approved','processing') then
      raise exception 'only approved payouts can be marked paid';
    end if;
    if v.approved_by is null or v.approved_at is null or v.approved_by=v_actor then
      raise exception 'a different finance administrator must confirm an approved payout';
    end if;
    if length(trim(coalesce(p_proof_uri,'')))<8 then
      raise exception 'external transfer proof is required';
    end if;

    select id into v_seller_account from public.ledger_accounts
     where account_code='seller_payable_' || replace(v.seller_id::text,'-','')
       and owner_user_id=v.seller_id and account_type='liability'
       and currency='BDT' and is_active for update;
    select id into v_cash_account from public.ledger_accounts
     where account_code='cash_clearing' and account_type='asset'
       and currency='BDT' and is_active;
    if v_seller_account is null or v_cash_account is null then
      raise exception 'seller payable or cash clearing account is missing';
    end if;

    select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint
      into v_balance
      from public.journal_lines jl
     where jl.account_id=v_seller_account;
    if v_balance < v.amount_paisa then
      raise exception 'payout exceeds posted seller payable ledger balance';
    end if;

    -- Fail closed if this payout's journal key already exists. The generic
    -- post_journal_entry RPC returns an existing ID on collision, which is not
    -- sufficient proof that this settlement created its own debit.
    insert into public.journal_entries(
      idempotency_key,source_type,source_id,description,posted_by
    ) values (
      'seller-payout:' || v.id::text,
      'seller_payout',v.id,
      'Externally verified seller payout; proof ' || trim(p_proof_uri),
      v_actor
    )
    on conflict(idempotency_key) do nothing
    returning id into v_journal_entry;
    if v_journal_entry is null then
      raise exception 'payout journal idempotency key already exists; manual reconciliation required';
    end if;
    insert into public.journal_lines(
      journal_entry_id,account_id,debit_paisa,credit_paisa
    ) values
      (v_journal_entry,v_seller_account,v.amount_paisa,0),
      (v_journal_entry,v_cash_account,0,v.amount_paisa);

    update public.payouts set status='paid',reviewed_by=v_actor,reviewed_at=now(),
      paid_by=v_actor,paid_at=now(),proof_uri=trim(p_proof_uri)
     where id=p_payout_id;
  end if;

  insert into public.payout_reviews(payout_id,decision,reviewer_id,reason,proof_uri)
  values(p_payout_id,p_decision,v_actor,trim(p_reason),
         case when p_decision='paid' then trim(p_proof_uri) else null end)
  on conflict(payout_id,decision) do nothing;
end;
$$;
revoke all on function public.admin_review_payout(uuid,text,text,text) from public,anon;
grant execute on function public.admin_review_payout(uuid,text,text,text) to authenticated;

commit;

-- Release blockers (must be resolved before deployment):
-- A) Review the existing refund completion flow and post seller payable reversals
--    with a tested partial-refund allocation; this draft does not alter refunds.
-- B) Add integration tests with two distinct finance admins and a seller account.
-- C) Verify seller statement/request_seller_payout uses the same NET commission
--    semantics and that adjustments are reflected in the posted liability.
-- D) Verify all SECURITY DEFINER grants/search_path and the cash-clearing source.
-- E) Apply only to a disposable Staging clone first; never to Production directly.
