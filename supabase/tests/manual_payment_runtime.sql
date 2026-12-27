\set ON_ERROR_STOP on
select set_config('request.jwt.claim.role','service_role',false);

-- The migration creates two disabled provider settings and server-only tables.
do $test$ begin
 if (select count(*) from public.manual_payment_provider_settings where enabled)<>0 then
   raise exception 'providers must default disabled';
 end if;
 if has_table_privilege('authenticated','public.manual_payment_submissions','select')
   or has_table_privilege('authenticated','public.manual_payment_submissions','insert') then
   raise exception 'authenticated role must have no direct submission access';
 end if;
 if has_function_privilege('authenticated',
   'public.finalize_manual_payment_review(uuid,text,text,boolean,bigint,uuid)','execute') then
   raise exception 'authenticated must not execute trusted finalizer';
 end if;
end $test$;

update public.manual_payment_provider_settings
   set enabled=true,account_type='pra',recipient_name='Approved PRA',
       account_number_ciphertext='ciphertext-placeholder-long-enough-123456',
       approval_reference='provider-approval-ref',approved_at=now()
 where provider='bkash';

-- Claim creation is atomic with the audit event and provider transaction ID is unique.
do $test$
declare v_id uuid; v_count integer;
begin
 v_id:=public.submit_manual_payment_claim(
  '92000000-0000-0000-0000-000000000001','91000000-0000-0000-0000-000000000001',
  'bkash','TX-APPROVE',null,9900,now());
 select count(*) into v_count from public.manual_payment_audit_events
  where submission_id=v_id and event_type='submitted';
 if v_count<>1 then raise exception 'submission audit event missing'; end if;
 if (select status from public.manual_payment_submissions where id=v_id)<>'submitted' then
  raise exception 'submission status incorrect';
 end if;
end $test$;

-- Duplicate provider transaction IDs cannot be reused by another customer/order.
do $test$ begin
 perform public.submit_manual_payment_claim(
  '92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000002',
  'bkash','TX-APPROVE',null,15000,now());
 raise exception 'duplicate transaction ID unexpectedly accepted';
exception when unique_violation then null;
end $test$;

-- Order ownership, amount mismatch, and unapproved provider fail closed.
do $test$ declare v_failed boolean:=false; begin
 begin
  perform public.submit_manual_payment_claim(
   '92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000001',
   'bkash','TX-IDOR',null,15000,now());
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'cross-customer order claim unexpectedly accepted'; end if;
end $test$;

do $test$ declare v_failed boolean:=false; begin
 begin
  perform public.submit_manual_payment_claim(
   '92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000002',
   'nagad','TX-NAGAD-DISABLED',null,15000,now());
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'disabled Nagad unexpectedly accepted'; end if;
end $test$;

-- Ordinary personal wallets are not accepted for commercial collection.
update public.manual_payment_provider_settings set account_type='personal' where provider='bkash';
do $test$ declare v_failed boolean:=false; begin
 begin
  perform public.submit_manual_payment_claim(
   '92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000002',
   'bkash','TX-PERSONAL-WALLET',null,15000,now());
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'ordinary personal wallet unexpectedly accepted'; end if;
end $test$;
update public.manual_payment_provider_settings set account_type='pra' where provider='bkash';

-- Reviewer role and active status are rechecked in the trusted database function.
do $test$ declare v_failed boolean:=false; begin
 begin
  perform public.finalize_manual_payment_review(
   (select id from public.manual_payment_submissions where transaction_id_normalized='TX-APPROVE'),
   'approve','verified from official wallet statement',true,9800,'91000000-0000-0000-0000-000000000003');
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'amount mismatch unexpectedly approved'; end if;
end $test$;

-- Successful approval creates one payment, paid order and audit event. Duplicate retry is idempotent.
do $test$
declare v_id uuid; v_payment uuid; v_again uuid; v_count integer;
begin
 select id into v_id from public.manual_payment_submissions where transaction_id_normalized='TX-APPROVE';
 v_payment:=public.finalize_manual_payment_review(v_id,'approve','verified statement',true,9900,
   '91000000-0000-0000-0000-000000000003');
 v_again:=public.finalize_manual_payment_review(v_id,'approve','retry',true,9900,
   '91000000-0000-0000-0000-000000000003');
 if v_payment is null or v_again<>v_payment then raise exception 'approval retry was not idempotent'; end if;
 if (select status from public.orders where id='92000000-0000-0000-0000-000000000001')<>'paid' then
  raise exception 'order was not marked paid';
 end if;
 select count(*) into v_count from public.payment_records where order_id='92000000-0000-0000-0000-000000000001';
 if v_count<>1 then raise exception 'expected exactly one payment record'; end if;
 select count(*) into v_count from public.manual_payment_audit_events where submission_id=v_id and event_type='approved';
 if v_count<>1 then raise exception 'expected exactly one approval audit event'; end if;
end $test$;

-- Rejected submission must not create a payment record.
do $test$
declare v_id uuid; v_count integer;
begin
 v_id:=public.submit_manual_payment_claim(
  '92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000002',
  'bkash','TX-REJECT',null,15000,now());
 perform public.finalize_manual_payment_review(v_id,'reject','not found in wallet statement',false,null,
   '91000000-0000-0000-0000-000000000003');
 if (select status from public.manual_payment_submissions where id=v_id)<>'rejected' then
  raise exception 'reject decision did not persist rejected status';
 end if;
 select count(*) into v_count from public.manual_payment_audit_events
  where submission_id=v_id and event_type='rejected';
 if v_count<>1 then raise exception 'rejection audit event missing'; end if;
 select count(*) into v_count from public.payment_records where order_id='92000000-0000-0000-0000-000000000002';
 if v_count<>0 then raise exception 'rejected submission created payment record'; end if;
end $test$;

-- An inactive Admin cannot approve a payment, even through the trusted review RPC.
do $test$
declare v_id uuid; v_failed boolean:=false;
begin
 v_id:=public.submit_manual_payment_claim(
  '92000000-0000-0000-0000-000000000002','91000000-0000-0000-0000-000000000002',
  'bkash','TX-INACTIVE-ADMIN',null,15000,now());
 begin
  perform public.finalize_manual_payment_review(v_id,'approve','attempt by inactive admin',true,15000,
    '91000000-0000-0000-0000-000000000004');
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'inactive Admin unexpectedly approved payment'; end if;
 if (select status from public.manual_payment_submissions where id=v_id)<>'submitted' then
  raise exception 'inactive Admin changed submission state';
 end if;
end
$test$;

-- Failed accounting/posting rolls back submission approval and leaves order unpaid.
do $test$
declare v_id uuid; v_status text;
begin
 v_id:=public.submit_manual_payment_claim(
  '92000000-0000-0000-0000-000000000003','91000000-0000-0000-0000-000000000001',
  'bkash','TX-ROLLBACK',null,5000,now());
 begin
  perform public.finalize_manual_payment_review(v_id,'approve','test rollback',true,5000,
    '91000000-0000-0000-0000-000000000003');
  raise exception 'simulated posting failure was not raised';
 exception when raise_exception then
  if sqlerrm='simulated posting failure was not raised' then raise; end if;
 end;
 select status into v_status from public.manual_payment_submissions where id=v_id;
 if v_status<>'submitted' then raise exception 'failed posting did not roll back approval'; end if;
 if (select status from public.orders where id='92000000-0000-0000-0000-000000000003')<>'pending_payment' then
  raise exception 'failed posting changed order status';
 end if;
end $test$;

-- Audit log cannot be edited or deleted.
do $test$ declare v_failed boolean:=false; begin
 begin
  update public.manual_payment_audit_events set reason='tampered';
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'audit mutation unexpectedly succeeded'; end if;
end $test$;

select 'manual payment runtime gate passed' as result;

-- Leave a dedicated submission pending for the two-session concurrency gate.
do $test$
begin
 perform public.submit_manual_payment_claim(
  '92000000-0000-0000-0000-000000000004','91000000-0000-0000-0000-000000000002',
  'bkash','TX-CONCURRENT',null,12000,now());
end
$test$;



-- Audited receiving-account clearing disables the provider and removes ciphertext
-- while retaining payment claims and their historical audit trail.
do $test$
declare v_before integer; v_after integer; v_events integer;
begin
 select count(*) into v_before from public.manual_payment_submissions;
 perform public.clear_manual_payment_provider_account(
   'bkash','91000000-0000-0000-0000-000000000003','owner requested account removal');
 if (select enabled from public.manual_payment_provider_settings where provider='bkash') then
   raise exception 'clear operation left provider enabled';
 end if;
 if (select account_number_ciphertext from public.manual_payment_provider_settings where provider='bkash') is not null
    or (select recipient_name from public.manual_payment_provider_settings where provider='bkash') is not null
    or (select approval_reference from public.manual_payment_provider_settings where provider='bkash') is not null
    or (select approved_at from public.manual_payment_provider_settings where provider='bkash') is not null then
   raise exception 'clear operation retained receiving-account data or approval metadata';
 end if;
 select count(*) into v_after from public.manual_payment_submissions;
 if v_after<>v_before then raise exception 'clear operation deleted payment history'; end if;
 select count(*) into v_events from public.manual_payment_provider_audit_events
  where provider='bkash' and actor_id='91000000-0000-0000-0000-000000000003'
    and event_type='account_cleared';
 if v_events<>1 then raise exception 'provider clear audit event missing'; end if;
end
$test$;

-- Only an active Admin may clear a receiving account.
do $test$
declare v_failed boolean:=false;
begin
 begin
  perform public.clear_manual_payment_provider_account(
    'nagad','91000000-0000-0000-0000-000000000004','inactive admin attempt');
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'inactive Admin cleared provider account'; end if;
end
$test$;

-- Provider lifecycle audit is immutable.
do $test$
declare v_failed boolean:=false;
begin
 begin
  update public.manual_payment_provider_audit_events set reason='tampered';
 exception when others then v_failed:=true;
 end;
 if not v_failed then raise exception 'provider audit mutation unexpectedly succeeded'; end if;
end
$test$;
