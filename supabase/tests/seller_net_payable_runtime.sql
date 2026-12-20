-- Isolated seller NET payable payment + payout accounting runtime tests.
\set ON_ERROR_STOP on

insert into public.orders(
  order_number,customer_id,seller_id,feature_key,status,currency,
  subtotal_paisa,commission_paisa,total_paisa
) values (
  'NET-TEST-0001',
  '00000000-0000-0000-0000-000000000004',
  '00000000-0000-0000-0000-000000000001',
  'digital_product','pending','BDT',10000,8000,10000
);
select id as net_order_id from public.orders where order_number='NET-TEST-0001' \gset

insert into public.payments(
  order_id,provider,provider_reference,idempotency_key,amount_paisa,status,evidence_uri
) values (
  :'net_order_id'::uuid,'manual_test','test-provider-ref-001',
  'net-payment-idempotency-0001',10000,'submitted','https://proof.example/payment-001'
);
select id as net_payment_id from public.payments
 where idempotency_key='net-payment-idempotency-0001' \gset

-- Finance Admin A approves payment. This must post 10,000 received,
-- 8,000 seller NET payable, and 2,000 retained clearing.
select set_config('test.net_payment_id', :'net_payment_id', false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payment(:'net_payment_id'::uuid,'approved','Verified provider evidence');

-- A duplicate approval must fail and not create another journal.
do $$
declare v_message text;
begin
  begin
    perform public.admin_review_payment(
       current_setting('test.net_payment_id')::uuid,
      'approved','Duplicate approval attempt'
    );
    raise exception 'TEST FAILED: duplicate payment approval succeeded';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message <> 'payment is not awaiting review' then
      raise exception 'TEST FAILED: unexpected duplicate payment error: %',v_message;
    end if;
  end;
end $$;

begin;

-- A stale/mismatched payment journal key must not be accepted as a successful
-- payment recognition. The payment and order state must roll back atomically.
reset role;
insert into public.orders(
  order_number,customer_id,seller_id,feature_key,status,currency,
  subtotal_paisa,commission_paisa,total_paisa
) values (
  'NET-TEST-COLLISION',
  '00000000-0000-0000-0000-000000000004',
  '00000000-0000-0000-0000-000000000001',
  'digital_product','pending','BDT',2000,1500,2000
);
insert into public.payments(
  order_id,provider,provider_reference,idempotency_key,amount_paisa,status,evidence_uri
)
select id,'manual_test','test-provider-ref-collision',
       'net-payment-idempotency-collision',2000,'submitted',
       'https://proof.example/payment-collision'
  from public.orders where order_number='NET-TEST-COLLISION';
insert into public.journal_entries(idempotency_key,source_type,source_id,description)
select 'customer-payment:'||p.id::text,'wrong_source',p.id,'Pre-existing mismatched payment journal key'
  from public.payments p where p.idempotency_key='net-payment-idempotency-collision';
select set_config('test.net_payment_collision_id',
  (select id::text from public.payments where idempotency_key='net-payment-idempotency-collision'),false);

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $$
declare v_message text;
begin
  begin
    perform public.admin_review_payment(
      current_setting('test.net_payment_collision_id')::uuid,
      'approved','Attempt payment journal collision'
    );
    raise exception 'TEST FAILED: pre-existing journal key accepted as payment recognition';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message <> 'customer payment journal idempotency key already exists; manual reconciliation required' then
      raise exception 'TEST FAILED: unexpected payment collision rejection: %',v_message;
    end if;
  end;
end $$;
reset role;

do $$
declare v_payment_status text; v_order_status text; v_lines int;
begin
  select p.status,o.status into v_payment_status,v_order_status
    from public.payments p join public.orders o on o.id=p.order_id
   where p.idempotency_key='net-payment-idempotency-collision';
  select count(*) into v_lines from public.journal_lines jl
   join public.journal_entries je on je.id=jl.journal_entry_id
   where je.idempotency_key='customer-payment:'||
     (select id::text from public.payments where idempotency_key='net-payment-idempotency-collision');
  if v_payment_status<>'submitted' or v_order_status<>'pending' or v_lines<>0 then
    raise exception 'TEST FAILED: payment collision changed payment/order or posted lines %, %, %',
      v_payment_status,v_order_status,v_lines;
  end if;
end $$;

rollback;

-- The payout row is test fixture setup, not a direct authenticated write.
-- The actual approval and paid-state transitions below run as separate admins.
insert into public.payouts(
  seller_id,idempotency_key,amount_paisa,method,destination_masked
) values (
  '00000000-0000-0000-0000-000000000001',
  'net-payout-idempotency-0001',3000,'bank_transfer','***1234'
);
select id as net_payout_id from public.payouts
 where idempotency_key='net-payout-idempotency-0001' \gset
select set_config('test.net_payout_id', :'net_payout_id', false);

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payout(:'net_payout_id'::uuid,'approved','Payout approved by Admin A',null);

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.admin_review_payout(
  :'net_payout_id'::uuid,'paid','External transfer evidence verified',
  'https://proof.example/payout-001'
);

-- Validate the actual journal lines and seller liability balance.
reset role;
do $$
declare
  v_seller_account uuid;
  v_cash_account uuid;
  v_retained_account uuid;
  v_payment_id uuid;
  v_payout_id uuid;
  v_seller_balance bigint;
  v_cash_balance bigint;
  v_retained_balance bigint;
  v_payment_journals int;
  v_payout_journals int;
begin
  select id into v_seller_account from public.ledger_accounts
   where account_code='seller_payable_00000000000000000000000000000001';
  select id into v_cash_account from public.ledger_accounts where account_code='cash_clearing';
  select id into v_retained_account from public.ledger_accounts where account_code='marketplace_retained_clearing';
  select id into v_payment_id from public.payments where idempotency_key='net-payment-idempotency-0001';
  select id into v_payout_id from public.payouts where idempotency_key='net-payout-idempotency-0001';

  if v_seller_account is null or v_cash_account is null or v_retained_account is null then
    raise exception 'TEST FAILED: required ledger accounts missing';
  end if;

  select coalesce(sum(credit_paisa-debit_paisa),0)::bigint into v_seller_balance
    from public.journal_lines where account_id=v_seller_account;
  select coalesce(sum(debit_paisa-credit_paisa),0)::bigint into v_cash_balance
    from public.journal_lines where account_id=v_cash_account;
  select coalesce(sum(credit_paisa-debit_paisa),0)::bigint into v_retained_balance
    from public.journal_lines where account_id=v_retained_account;

  select count(*) into v_payment_journals from public.journal_entries
   where idempotency_key='customer-payment:'||v_payment_id::text;
  select count(*) into v_payout_journals from public.journal_entries
   where idempotency_key='seller-payout:'||v_payout_id::text;

  if v_payment_journals<>1 or v_payout_journals<>1 then
    raise exception 'TEST FAILED: payment/payout journal idempotency counts %, %',v_payment_journals,v_payout_journals;
  end if;
  if v_seller_balance<>5000 or v_cash_balance<>7000 or v_retained_balance<>2000 then
    raise exception 'TEST FAILED: expected seller/cash/retained balances 5000/7000/2000, got %/%/%',
      v_seller_balance,v_cash_balance,v_retained_balance;
  end if;
  if (select status from public.payouts where id=v_payout_id)<>'paid' then
    raise exception 'TEST FAILED: payout not marked paid';
  end if;
  if (select approved_by from public.payouts where id=v_payout_id)
       <>'00000000-0000-0000-0000-000000000002'::uuid
     or (select paid_by from public.payouts where id=v_payout_id)
       <>'00000000-0000-0000-0000-000000000003'::uuid then
    raise exception 'TEST FAILED: payout maker-checker actors incorrect';
  end if;
end $$;

-- Duplicate settlement cannot post another journal.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
do $$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
       current_setting('test.net_payout_id')::uuid,
      'paid','Duplicate payout settlement','https://proof.example/payout-001'
    );
    raise exception 'TEST FAILED: duplicate payout settlement succeeded';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message <> 'payout is not reviewable' then
      raise exception 'TEST FAILED: unexpected duplicate payout error: %',v_message;
    end if;
  end;
end $$;
reset role;

\echo 'Seller NET payable payment/payout accounting runtime tests passed.'
