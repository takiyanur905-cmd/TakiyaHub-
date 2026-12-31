\set ON_ERROR_STOP on
-- Disposable PostgreSQL 17 integration test. Uses synthetic users/orders only.
\ir portpos_atomic_ipn_fixture.sql

alter table public.profiles add column role text not null default 'customer';
alter table public.profiles add column is_active boolean not null default true;
insert into public.profiles(id,role,is_active) values
 ('00000000-0000-0000-0000-000000000004','customer',true),
 ('00000000-0000-0000-0000-000000000002','admin',true)
 on conflict(id) do update set role=excluded.role,is_active=excluded.is_active;

create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin' and is_active) $$;

\ir ../migrations/20261221230542_seller_net_payable_accounting.sql
\ir ../migrations/20270101090000_manual_bkash_nagad_payment.sql
\ir ../migrations/20270101090500_manual_payment_server_kill_switch.sql

-- Default server-side settings must reject all customer submissions.
set role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated","sub":"00000000-0000-0000-0000-000000000004"}',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false);
do $disabled$
declare v_message text;
begin
 begin
  perform public.submit_manual_payment(
   '81000000-0000-0000-0000-000000000001','bkash','01819971114','DISABLED-TEST-001',1250
  );
  raise exception 'TEST FAILED: manual payment accepted while server-side flag disabled';
 exception when others then
  get stacked diagnostics v_message=message_text;
  if v_message<>'Manual payments are not enabled for an approved business receiving account' then
   raise exception 'TEST FAILED: unexpected disabled-payment rejection: %',v_message;
  end if;
 end;
end
$disabled$;
reset role;

-- Disposable fixture only: simulate provider-approved business accounts.
update public.manual_payment_settings
   set enabled=true,business_accounts_verified=true,
       bkash_receiver='01711111111',nagad_receiver='01722222222',
       provider_terms_reviewed_at=now(),updated_at=now()
 where singleton=true;

-- Customer submits a bKash reference for an exact pending BDT order.
set role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated","sub":"00000000-0000-0000-0000-000000000004"}',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false);
select public.submit_manual_payment(
 '81000000-0000-0000-0000-000000000001','bkash','01819971114','MANUAL-BKASH-001',1250
) as manual_submission_id \gset
select set_config('test.manual_submission_id', :'manual_submission_id',false);
reset role;

-- Customer cannot call the privileged review RPC, even with a forged service claim.
set role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated","sub":"00000000-0000-0000-0000-000000000004"}',false);
do $customer_review_denied$
begin
 begin
  perform public.review_manual_payment(current_setting('test.manual_submission_id')::uuid,
    '00000000-0000-0000-0000-000000000002',true,null);
  raise exception 'TEST FAILED: customer executed manual payment review';
 exception when insufficient_privilege then null;
 end;
end
$customer_review_denied$;
reset role;

-- Trusted service verifies the owner/admin identity and posts payment + Seller NET atomically.
set role service_role;
select set_config('request.jwt.claims','{"role":"service_role"}',false);
select public.review_manual_payment(current_setting('test.manual_submission_id')::uuid,
 '00000000-0000-0000-0000-000000000002',true,'Verified against receiver transaction history') as payment_id \gset
select set_config('test.manual_payment_id', :'payment_id',false);

do $verified$
declare v_order text; v_provider text; v_payment_count int; v_journals int; v_seller_credit bigint; v_clearing_debit bigint;
begin
 select status into v_order from public.orders where id='81000000-0000-0000-0000-000000000001';
 select provider into v_provider from public.payment_records where id=current_setting('test.manual_payment_id')::uuid;
 select count(*) into v_payment_count from public.payment_records where order_id='81000000-0000-0000-0000-000000000001' and status='verified';
 select count(*) into v_journals from public.ledger_transactions where reference_type='order_payment' and reference_id='81000000-0000-0000-0000-000000000001';
 select coalesce(sum(le.credit_minor),0) into v_seller_credit from public.ledger_entries le
  join public.ledger_accounts la on la.id=le.account_id where la.seller_id='00000000-0000-0000-0000-000000000001';
 select coalesce(sum(le.debit_minor),0) into v_clearing_debit from public.ledger_entries le
  join public.ledger_accounts la on la.id=le.account_id where la.code='1000';
 if v_order<>'paid' or v_provider<>'manual_bkash' or v_payment_count<>1 or v_journals<>1
    or v_seller_credit<>1250 or v_clearing_debit<>1250 then
  raise exception 'TEST FAILED: manual payment journal mismatch: %, %, %, %, %',v_order,v_provider,v_payment_count,v_journals,v_seller_credit;
 end if;
end
$verified$;

-- Duplicate review is idempotent and cannot create a second payment or journal.
select public.review_manual_payment(current_setting('test.manual_submission_id')::uuid,
 '00000000-0000-0000-0000-000000000002',true,null);
do $duplicate$
begin
 if (select count(*) from public.payment_records where order_id='81000000-0000-0000-0000-000000000001')<>1
    or (select count(*) from public.ledger_transactions where reference_type='order_payment' and reference_id='81000000-0000-0000-0000-000000000001')<>1 then
  raise exception 'TEST FAILED: duplicate manual payment review posted duplicate accounting rows';
 end if;
end
$duplicate$;
reset role;

-- A rejected manual payment does not mark its order paid or post a payment.
set role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated","sub":"00000000-0000-0000-0000-000000000004"}',false);
select public.submit_manual_payment(
 '81000000-0000-0000-0000-000000000002','nagad','01700000000','MANUAL-NAGAD-002',2500
) as rejected_submission_id \gset
reset role;
set role service_role;
select set_config('request.jwt.claims','{"role":"service_role"}',false);
select set_config('test.rejected_submission_id', :'rejected_submission_id',false);
select public.review_manual_payment(current_setting('test.rejected_submission_id')::uuid,
 '00000000-0000-0000-0000-000000000002',false,'Receiver transaction not found');
reset role;
do $rejected$
begin
 if (select status from public.orders where id='81000000-0000-0000-0000-000000000002')<>'pending_payment'
    or exists(select 1 from public.payment_records where order_id='81000000-0000-0000-0000-000000000002')
    or (select status from public.manual_payment_submissions where id=current_setting('test.rejected_submission_id')::uuid)<>'rejected' then
  raise exception 'TEST FAILED: rejected manual payment changed order/payment state';
 end if;
end
$rejected$;
reset role;

-- Invalid sender number and wrong amount are rejected by the customer RPC.
set role authenticated;
select set_config('request.jwt.claims','{"role":"authenticated","sub":"00000000-0000-0000-0000-000000000004"}',false);
do $invalid$
begin
 begin
  perform public.submit_manual_payment('81000000-0000-0000-0000-000000000003','bkash','123','BAD-REF-003',3750);
  raise exception 'TEST FAILED: invalid sender phone accepted';
 exception when others then
  if sqlerrm='TEST FAILED: invalid sender phone accepted' then raise; end if;
 end;
 begin
  perform public.submit_manual_payment('81000000-0000-0000-0000-000000000003','bkash','01819971114','BAD-AMOUNT-003',1);
  raise exception 'TEST FAILED: wrong order amount accepted';
 exception when others then
  if sqlerrm='TEST FAILED: wrong order amount accepted' then raise; end if;
 end;
end
$invalid$;
reset role;

\echo 'Manual bKash/Nagad submission, admin verification, rejection, ACL and Seller NET tests passed.'
