\set ON_ERROR_STOP on
begin;

-- Non-service callers cannot execute the trusted payment finalizer.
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

-- Successful finalization posts payment/order and attempt state together.
select public.record_verified_portpos_payment(
 '83000000-0000-0000-0000-000000000001','portpos-invoice-atomic-1','TH-ATOMIC-1',1250
) as first_payment_id \gset
select set_config('test.first_payment_id', :'first_payment_id', true);

do $$
declare v_order text; v_attempt text; v_count integer;
begin
 select status into v_order from public.orders where id='81000000-0000-0000-0000-000000000001';
 select status into v_attempt from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000001';
 select count(*) into v_count from public.payment_records where order_id='81000000-0000-0000-0000-000000000001';
 if v_order<>'paid' or v_attempt<>'verified' or v_count<>1 then
  raise exception 'Successful IPN did not atomically finalize order/attempt/payment: %, %, %',v_order,v_attempt,v_count;
 end if;
 if (select commission_minor from public.payment_records where order_id='81000000-0000-0000-0000-000000000001')<>1250 then
  raise exception 'PortPos payment did not preserve the full captured amount as Seller NET payable';
 end if;
end $$;

-- Duplicate callback returns the same payment and creates no duplicate journal/payment.
select public.record_verified_portpos_payment(
 '83000000-0000-0000-0000-000000000001','portpos-invoice-atomic-1','TH-ATOMIC-1',1250
) as duplicate_payment_id \gset
select set_config('test.duplicate_payment_id', :'duplicate_payment_id', true);
do $$
declare v_count integer;
begin
 select count(*) into v_count from public.payment_records where order_id='81000000-0000-0000-0000-000000000001';
 if v_count<>1 then raise exception 'Duplicate IPN created % payment records',v_count; end if;
 if current_setting('test.duplicate_payment_id',true) is distinct from current_setting('test.first_payment_id',true) then
   raise exception 'Duplicate IPN returned a different payment ID';
 end if;
end $$;

-- Wrong invoice/amount must be rejected without changing attempt or order.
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

-- A downstream ledger/payment failure must roll back attempt finalization too.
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
declare v_attempt text; v_order text; v_count integer;
begin
 select status into v_attempt from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000003';
 select status into v_order from public.orders where id='81000000-0000-0000-0000-000000000003';
 select count(*) into v_count from public.payment_records where order_id='81000000-0000-0000-0000-000000000003';
 if v_attempt<>'pending' or v_order<>'pending_payment' or v_count<>0 then
  raise exception 'Failed posting did not roll back all state: %, %, %',v_attempt,v_order,v_count;
 end if;
end $$;

reset role;
rollback;
\echo 'PortPos atomic IPN finalization Release Gate passed.'
