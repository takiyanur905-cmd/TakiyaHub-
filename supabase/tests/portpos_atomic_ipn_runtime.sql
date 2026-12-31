\set ON_ERROR_STOP on
begin;
set role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated"}',true);
do $$
begin
 begin
  perform public.record_verified_portpos_payment(
   '83000000-0000-0000-0000-000000000001','portpos-invoice-atomic-1','TH-ATOMIC-1',1250
  );
  raise exception 'Authenticated role unexpectedly finalized a payment';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;

set role service_role;
select set_config('request.jwt.claims','{"role":"service_role"}',true);
select public.record_verified_portpos_payment(
 '83000000-0000-0000-0000-000000000001','portpos-invoice-atomic-1','TH-ATOMIC-1',1250
) as first_payment_id \gset
select set_config('test.first_payment_id', :'first_payment_id', true);

do $$
declare v_order text; v_attempt text; v_payments integer; v_journals integer;
        v_seller_credit bigint; v_clearing_debit bigint; v_balanced boolean;
begin
 select status into v_order from public.orders where id='81000000-0000-0000-0000-000000000001';
 select status into v_attempt from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000001';
 select count(*) into v_payments from public.payment_records where order_id='81000000-0000-0000-0000-000000000001';
 select count(*) into v_journals from public.ledger_transactions
  where reference_type='order_payment' and reference_id='81000000-0000-0000-0000-000000000001';
 select coalesce(sum(le.credit_minor),0) into v_seller_credit
  from public.ledger_entries le join public.ledger_accounts la on la.id=le.account_id
  where la.seller_id='00000000-0000-0000-0000-000000000001';
 select coalesce(sum(le.debit_minor),0) into v_clearing_debit
  from public.ledger_entries le join public.ledger_accounts la on la.id=le.account_id
  where la.code='1000';
 select public.ledger_transaction_is_balanced(lt.id) into v_balanced
  from public.ledger_transactions lt
  where lt.reference_type='order_payment' and lt.reference_id='81000000-0000-0000-0000-000000000001';
 if v_order<>'paid' or v_attempt<>'verified' or v_payments<>1 or v_journals<>1
    or v_seller_credit<>1250 or v_clearing_debit<>1250 or v_balanced is distinct from true
    or (select commission_minor from public.orders where id='81000000-0000-0000-0000-000000000001')<>1250 then
  raise exception 'Real Seller NET journal did not reconcile: order %, attempt %, payments %, journals %, seller credit %, clearing debit %, balanced %',
   v_order,v_attempt,v_payments,v_journals,v_seller_credit,v_clearing_debit,v_balanced;
 end if;
end $$;

select public.record_verified_portpos_payment(
 '83000000-0000-0000-0000-000000000001','portpos-invoice-atomic-1','TH-ATOMIC-1',1250
) as duplicate_payment_id \gset
select set_config('test.duplicate_payment_id', :'duplicate_payment_id', true);
do $$
declare v_payments integer; v_journals integer;
begin
 select count(*) into v_payments from public.payment_records where order_id='81000000-0000-0000-0000-000000000001';
 select count(*) into v_journals from public.ledger_transactions
  where reference_type='order_payment' and reference_id='81000000-0000-0000-0000-000000000001';
 if v_payments<>1 or v_journals<>1 then
  raise exception 'Duplicate IPN created extra payment/journal rows: %, %',v_payments,v_journals;
 end if;
 if current_setting('test.duplicate_payment_id',true) is distinct from current_setting('test.first_payment_id',true) then
   raise exception 'Duplicate IPN returned a different payment ID';
 end if;
end $$;

do $$
begin
 begin
  perform public.record_verified_portpos_payment(
   '83000000-0000-0000-0000-000000000002','wrong-invoice','TH-ATOMIC-2',2500
  );
  raise exception 'Wrong invoice was accepted';
 exception when others then
  if sqlerrm='Wrong invoice was accepted' then raise; end if;
 end;
end $$;
do $$
declare v_attempt text; v_order text;
begin
 select status into v_attempt from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000002';
 select status into v_order from public.orders where id='81000000-0000-0000-0000-000000000002';
 if v_attempt<>'pending' or v_order<>'pending_payment' then
  raise exception 'Mismatch changed state unexpectedly';
 end if;
end $$;

do $$
begin
 begin
  perform public.record_verified_portpos_payment(
   '83000000-0000-0000-0000-000000000003','portpos-invoice-atomic-3','force-fail',3750
  );
  raise exception 'Simulated posting failure was not propagated';
 exception when others then
  if sqlerrm='Simulated posting failure was not propagated' then raise; end if;
 end;
end $$;
do $$
declare v_attempt text; v_order text; v_payments integer; v_journals integer;
begin
 select status into v_attempt from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000003';
 select status into v_order from public.orders where id='81000000-0000-0000-0000-000000000003';
 select count(*) into v_payments from public.payment_records where order_id='81000000-0000-0000-0000-000000000003';
 select count(*) into v_journals from public.ledger_transactions
  where reference_type='order_payment' and reference_id='81000000-0000-0000-0000-000000000003';
 if v_attempt<>'pending' or v_order<>'pending_payment' or v_payments<>0 or v_journals<>0 then
  raise exception 'Failed posting did not roll back all state: %, %, %, %',v_attempt,v_order,v_payments,v_journals;
 end if;
end $$;
reset role;
rollback;
\echo 'PortPos + real Seller NET ledger atomic Release Gate passed.'
