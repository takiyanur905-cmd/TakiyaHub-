-- Staging payment approval -> seller payable recognition runtime regression.
-- Run after the payout lifecycle and concurrency tests in the disposable fixture.
\set ON_ERROR_STOP on

insert into public.orders(
  order_number,customer_id,seller_id,status,currency,
  subtotal_paisa,commission_paisa,total_paisa
) values(
  'FIX-PAYMENT-EARNING-001',
  '00000000-0000-0000-0000-000000000004',
  '00000000-0000-0000-0000-000000000001',
  'awaiting_payment','BDT',10000,1000,10000
);
select id as earning_order_id from public.orders
 where order_number='FIX-PAYMENT-EARNING-001' \gset
insert into public.payments(order_id,provider,idempotency_key,amount_paisa,status,evidence_uri)
values(:'earning_order_id'::uuid,'manual_review','test-payment-earning-001',10000,
       'submitted','https://proof.example/payment-earning-001');
select id as earning_payment_id from public.payments
 where idempotency_key='test-payment-earning-001' \gset

-- Finance Admin A approves the evidenced payment.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payment(
  :'earning_payment_id'::uuid,'approved','Payment evidence verified'
);
reset role;

do $test$
declare
  v_comm public.commissions%rowtype;
  v_balance bigint;
  v_journals integer;
  v_lines integer;
  v_debits bigint;
  v_credits bigint;
begin
  select * into v_comm from public.commissions
   where order_id=(select id from public.orders where order_number='FIX-PAYMENT-EARNING-001')
     and seller_id='00000000-0000-0000-0000-000000000001';
  if not found or v_comm.amount_paisa<>1000 or v_comm.status<>'approved' then
    raise exception 'TEST FAILED: approved seller earning row missing or incorrect';
  end if;

  select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint
    into v_balance
    from public.journal_lines jl
    where jl.account_id=(select id from public.ledger_accounts
      where account_code='seller-payable:00000000-0000-0000-0000-000000000001');
  if v_balance<>1500 then
    raise exception 'TEST FAILED: seller payable should increase to 1,500 paisa after earning recognition, got %',v_balance;
  end if;

  select count(*),coalesce(sum(jl.debit_paisa),0),coalesce(sum(jl.credit_paisa),0)
    into v_lines,v_debits,v_credits
    from public.journal_entries je
    join public.journal_lines jl on jl.journal_entry_id=je.id
   where je.idempotency_key='seller-earning:'||v_comm.id::text;
  select count(*) into v_journals from public.journal_entries
   where idempotency_key='seller-earning:'||v_comm.id::text;
  if v_journals<>1 or v_lines<>2 or v_debits<>1000 or v_credits<>1000 then
    raise exception 'TEST FAILED: seller earning journal must be one balanced 1,000-paisa entry';
  end if;
  if (select status from public.payments where idempotency_key='test-payment-earning-001')<>'approved'
     or (select status from public.orders where order_number='FIX-PAYMENT-EARNING-001')<>'paid' then
    raise exception 'TEST FAILED: payment/order approval state missing';
  end if;
end
$test$;

-- A retry cannot create a second commission or seller earning journal.
select set_config('test.payment_earning_id',(select id::text from public.payments where idempotency_key='test-payment-earning-001'),false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payment(
      current_setting('test.payment_earning_id')::uuid,
      'approved','Retry must not duplicate earning'
    );
    raise exception 'TEST FAILED: approved payment accepted a duplicate review';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message<>'payment is not awaiting review' then
      raise exception 'TEST FAILED: unexpected duplicate payment error: %',v_message;
    end if;
  end;
end
$test$;
reset role;

do $test$
begin
  if (select count(*) from public.journal_entries
      where idempotency_key like 'seller-earning:%')<>1 then
    raise exception 'TEST FAILED: payment retry created a duplicate seller earning journal';
  end if;
end
$test$;

-- An amount mismatch must fail closed and leave payment and order untouched.
insert into public.orders(
  order_number,customer_id,seller_id,status,currency,
  subtotal_paisa,commission_paisa,total_paisa
) values(
  'FIX-PAYMENT-EARNING-002',
  '00000000-0000-0000-0000-000000000004',
  '00000000-0000-0000-0000-000000000001',
  'awaiting_payment','BDT',10000,500,10000
);
select id as bad_order_id from public.orders
 where order_number='FIX-PAYMENT-EARNING-002' \gset
insert into public.payments(order_id,provider,idempotency_key,amount_paisa,status,evidence_uri)
values(:'bad_order_id'::uuid,'manual_review','test-payment-earning-002',9999,
       'submitted','https://proof.example/payment-earning-002');
select id as bad_payment_id from public.payments
 where idempotency_key='test-payment-earning-002' \gset

select set_config('test.payment_mismatch_id',(select id::text from public.payments where idempotency_key='test-payment-earning-002'),false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payment(
      current_setting('test.payment_mismatch_id')::uuid,
      'approved','Amount mismatch must be rejected'
    );
    raise exception 'TEST FAILED: payment amount mismatch was approved';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message<>'payment amount does not match order total' then
      raise exception 'TEST FAILED: unexpected payment mismatch error: %',v_message;
    end if;
  end;
end
$test$;
reset role;

do $test$
begin
  if (select status from public.payments where idempotency_key='test-payment-earning-002')<>'submitted'
     or (select status from public.orders where order_number='FIX-PAYMENT-EARNING-002')<>'awaiting_payment'
     or exists(select 1 from public.commissions
       where order_id=(select id from public.orders where order_number='FIX-PAYMENT-EARNING-002')) then
    raise exception 'TEST FAILED: rejected payment mismatch changed financial state';
  end if;
end
$test$;

-- A seller earning cannot exceed the total customer payment.
insert into public.orders(
  order_number,customer_id,seller_id,status,currency,
  subtotal_paisa,commission_paisa,total_paisa
) values(
  'FIX-PAYMENT-EARNING-003',
  '00000000-0000-0000-0000-000000000004',
  '00000000-0000-0000-0000-000000000001',
  'awaiting_payment','BDT',10000,10001,10000
);
select id as excess_order_id from public.orders
 where order_number='FIX-PAYMENT-EARNING-003' \gset
insert into public.payments(order_id,provider,idempotency_key,amount_paisa,status,evidence_uri)
values(:'excess_order_id'::uuid,'manual_review','test-payment-earning-003',10000,
       'submitted','https://proof.example/payment-earning-003');

select set_config('test.payment_excess_id',(select id::text from public.payments where idempotency_key='test-payment-earning-003'),false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payment(
      current_setting('test.payment_excess_id')::uuid,
      'approved','Excess seller earning must be rejected'
    );
    raise exception 'TEST FAILED: seller earning above order total was accepted';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message<>'seller earning amount cannot exceed the order total' then
      raise exception 'TEST FAILED: unexpected excess earning error: %',v_message;
    end if;
  end;
end
$test$;
reset role;

do $test$
begin
  if (select status from public.payments where idempotency_key='test-payment-earning-003')<>'submitted'
     or (select status from public.orders where order_number='FIX-PAYMENT-EARNING-003')<>'awaiting_payment'
     or exists(select 1 from public.commissions
       where order_id=(select id from public.orders where order_number='FIX-PAYMENT-EARNING-003')) then
    raise exception 'TEST FAILED: rejected excess earning changed financial state';
  end if;
end
$test$;

\echo 'Staging payment earning recognition tests passed.'
