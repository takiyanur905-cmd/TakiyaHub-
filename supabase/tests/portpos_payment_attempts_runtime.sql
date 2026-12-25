\set ON_ERROR_STOP on
begin;

-- One active attempt per order; a second simultaneous creation must fail.
insert into public.portpos_payment_attempts(
 order_id,provider_reference,amount_minor,status
) values (
 '81000000-0000-0000-0000-000000000001','TH-CI-PORTPOS-1-A',1250,'creating'
);
do $$
begin
 begin
  insert into public.portpos_payment_attempts(order_id,provider_reference,amount_minor,status)
  values('81000000-0000-0000-0000-000000000001','TH-CI-PORTPOS-1-B',1250,'creating');
  raise exception 'Second active payment attempt was accepted';
 exception when unique_violation then null;
 end;
end $$;

-- Invoice IDs are unique, and a verified row must carry invoice + timestamp.
update public.portpos_payment_attempts
 set invoice_id='portpos-ci-invoice-1',checkout_url='https://payment-sandbox.portpos.com/ci',
     status='pending'
 where provider_reference='TH-CI-PORTPOS-1-A';
do $$
begin
 begin
  update public.portpos_payment_attempts set status='verified'
   where provider_reference='TH-CI-PORTPOS-1-A';
  raise exception 'Verified attempt without verified_at was accepted';
 exception when check_violation then null;
 end;
end $$;
update public.portpos_payment_attempts
 set status='verified',provider_status='ACCEPTED',verified_at=now()
 where provider_reference='TH-CI-PORTPOS-1-A';

insert into public.portpos_payment_attempts(
 order_id,provider_reference,invoice_id,amount_minor,status
) values (
 '81000000-0000-0000-0000-000000000002','TH-CI-PORTPOS-2-A','portpos-ci-invoice-2',2500,'pending'
);
do $$
begin
 begin
  insert into public.portpos_payment_attempts(
   order_id,provider_reference,invoice_id,amount_minor,status
  ) values (
   '81000000-0000-0000-0000-000000000002','TH-CI-PORTPOS-2-B','portpos-ci-invoice-2',2500,'pending'
  );
  raise exception 'Duplicate provider invoice ID was accepted';
 exception when unique_violation then null;
 end;
end $$;

-- Uncertain provider outcomes must keep the order slot reserved until reconciled.
update public.portpos_payment_attempts set status='needs_review'
 where provider_reference='TH-CI-PORTPOS-2-A';
do $$
begin
 begin
  insert into public.portpos_payment_attempts(order_id,provider_reference,amount_minor,status)
  values('81000000-0000-0000-0000-000000000002','TH-CI-PORTPOS-2-UNCERTAIN-RETRY',2500,'creating');
  raise exception 'A second invoice was allowed while the first outcome was uncertain';
 exception when unique_violation then null;
 end;
end $$;

-- Only an explicitly reconciled failed attempt releases the active-order slot.
update public.portpos_payment_attempts set status='failed'
 where provider_reference='TH-CI-PORTPOS-2-A';
insert into public.portpos_payment_attempts(order_id,provider_reference,amount_minor,status)
values('81000000-0000-0000-0000-000000000002','TH-CI-PORTPOS-2-RETRY',2500,'creating');

-- Browser roles have neither table reads nor writes; service_role can read.
set role authenticated;
do $$
begin
 begin
  perform count(*) from public.portpos_payment_attempts;
  raise exception 'Authenticated role unexpectedly read payment attempts';
 exception when insufficient_privilege then null;
 end;
 begin
  insert into public.portpos_payment_attempts(order_id,provider_reference,amount_minor)
  values('81000000-0000-0000-0000-000000000002','TH-CI-AUTH-INSERT',2500);
  raise exception 'Authenticated role unexpectedly inserted payment attempt';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;

set role anon;
do $$
begin
 begin
  perform count(*) from public.portpos_payment_attempts;
  raise exception 'Anonymous role unexpectedly read payment attempts';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;

set role service_role;
do $$
declare n integer;
begin
 select count(*) into n from public.portpos_payment_attempts;
 if n<>3 then raise exception 'service_role expected 3 attempts, found %',n; end if;
end $$;
reset role;

rollback;
select 'PortPos payment-attempt SQL Release Gate passed' as result;
