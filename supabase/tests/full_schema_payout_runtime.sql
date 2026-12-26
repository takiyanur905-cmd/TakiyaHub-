\set ON_ERROR_STOP on
-- Runtime checks against actual migrations 001–009 plus maker-checker draft.
-- Runs only inside the disposable PostgreSQL CI service.
insert into auth.users(id,raw_user_meta_data) values
 ('10000000-0000-0000-0000-000000000001','{"display_name":"Seller One"}'),
 ('20000000-0000-0000-0000-000000000001','{"display_name":"Finance A"}'),
 ('30000000-0000-0000-0000-000000000001','{"display_name":"Finance B"}'),
 ('40000000-0000-0000-0000-000000000001','{"display_name":"Seller Two"}'),
 ('20000000-0000-0000-0000-000000000002','{"display_name":"Finance C"}');
update public.profiles
set role=case id
 when '10000000-0000-0000-0000-000000000001' then 'seller'::public.account_role
 when '20000000-0000-0000-0000-000000000001' then 'admin'::public.account_role
 when '30000000-0000-0000-0000-000000000001' then 'admin'::public.account_role
 when '40000000-0000-0000-0000-000000000001' then 'seller'::public.account_role
 when '20000000-0000-0000-0000-000000000002' then 'admin'::public.account_role
 else role end;
insert into public.ledger_accounts(code,name,account_type,currency,seller_id)
values('SELLER-TEST-0001','Seller One Payable','liability','BDT','10000000-0000-0000-0000-000000000001');
insert into public.ledger_transactions(id,reference_type,reference_id,memo,created_by)
values('51000000-0000-0000-0000-000000000001','test_seed',null,'Balanced disposable seller payable seed','20000000-0000-0000-0000-000000000001');
insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
select '51000000-0000-0000-0000-000000000001'::uuid,a.id,25000,0 from public.ledger_accounts a where a.code='1000'
union all
select '51000000-0000-0000-0000-000000000001'::uuid,a.id,0,25000 from public.ledger_accounts a where a.seller_id='10000000-0000-0000-0000-000000000001';
do $$ begin
 if not public.ledger_transaction_is_balanced('51000000-0000-0000-0000-000000000001'::uuid) then raise exception 'seed journal not balanced'; end if;
end $$;

-- Seller payable summary must use the same active BDT-liability scope as
-- request_seller_payout. Wrong account classifications/currencies must not
-- appear as withdrawable earnings.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$
declare
  v_currency char(3);
  v_amount bigint;
  v_message text;
begin
  select currency,accrued_payable_minor into v_currency,v_amount
    from public.get_seller_payable_summary();
  if v_currency<>'BDT' or v_amount<>25000 then
    raise exception 'valid BDT liability missing from seller payable summary: %/%',v_currency,v_amount;
  end if;
end $$;
reset role;

-- An asset account is not a seller payable, even if it has a credit balance.
update public.ledger_accounts set account_type='asset'
 where seller_id='10000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$
declare v_currency char(3); v_amount bigint; v_message text;
begin
  select currency,accrued_payable_minor into v_currency,v_amount
    from public.get_seller_payable_summary();
  if v_currency<>'BDT' or v_amount<>0 then
    raise exception 'asset account leaked into seller payable summary: %/%',v_currency,v_amount;
  end if;
  begin
    perform public.request_seller_payout(1000,null);
    raise exception 'payout accepted a seller asset account';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message<>'No accrued seller payable is available' then raise; end if;
  end;
end $$;
reset role;

-- A BDT-independent currency is also excluded from the seller's payable view.
update public.ledger_accounts set account_type='liability',currency='USD'
 where seller_id='10000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$
declare v_currency char(3); v_amount bigint; v_message text;
begin
  select currency,accrued_payable_minor into v_currency,v_amount
    from public.get_seller_payable_summary();
  if v_currency<>'BDT' or v_amount<>0 then
    raise exception 'non-BDT account leaked into seller payable summary: %/%',v_currency,v_amount;
  end if;
  begin
    perform public.request_seller_payout(1000,null);
    raise exception 'payout accepted a non-BDT seller account';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message<>'No accrued seller payable is available' then raise; end if;
  end;
end $$;
reset role;

-- Restore the valid fixture before exercising the normal payout lifecycle.
update public.ledger_accounts set account_type='liability',currency='BDT'
 where seller_id='10000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$
declare v_currency char(3); v_amount bigint;
begin
  select currency,accrued_payable_minor into v_currency,v_amount
    from public.get_seller_payable_summary();
  if v_currency<>'BDT' or v_amount<>25000 then
    raise exception 'seller payable summary did not recover after valid account restoration: %/%',v_currency,v_amount;
  end if;
end $$;
reset role;

insert into public.seller_payout_requests(id,seller_id,amount_minor)
values('60000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',10000);
do $$ begin
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>1 then raise exception 'initial payout event missing'; end if;
 begin
  insert into public.seller_payout_requests(id,seller_id,amount_minor)
  values('60000000-0000-0000-0000-000000000009','10000000-0000-0000-0000-000000000001',1000);
  raise exception 'second open payout request unexpectedly accepted';
 exception when unique_violation then null;
 end;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000001','approve',null,null);
do $$ begin
 begin
  perform public.admin_review_seller_payout('60000000-0000-0000-0000-000000000001','mark_paid',null,'BANK-REF-0001');
  raise exception 'same approver incorrectly settled payout';
 exception when others then
  if sqlerrm='same approver incorrectly settled payout' then raise; end if;
  if sqlerrm not like '%different finance administrator%' then raise; end if;
 end;
end $$;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000001','mark_paid',null,'BANK-REF-0001');
reset role;
do $$ begin
 if (select status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000001')<>'paid' then raise exception 'payout not paid'; end if;
 if (select approved_by from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000001')<>'20000000-0000-0000-0000-000000000001' then raise exception 'approver attribution lost'; end if;
 if (select paid_by from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000001')<>'30000000-0000-0000-0000-000000000001' then raise exception 'payer attribution missing'; end if;
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>3 then raise exception 'expected three payout lifecycle events'; end if;
 if (select count(*) from public.ledger_transactions where reference_type='seller_payout' and reference_id='60000000-0000-0000-0000-000000000001')<>1 then raise exception 'expected one payout journal'; end if;
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001' and new_status='paid')<>1 then raise exception 'paid event duplicated'; end if;
end $$;
insert into public.seller_payout_requests(id,seller_id,amount_minor)
values('60000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',5000);
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.admin_review_seller_payout('60000000-0000-0000-0000-000000000002','reject','no',null);
  raise exception 'short rejection reason incorrectly accepted';
 exception when others then
  if sqlerrm='short rejection reason incorrectly accepted' then raise; end if;
  if sqlerrm not like '%at least 5 characters%' then raise; end if;
 end;
end $$;
select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000002','reject','Insufficient evidence',null);
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$ begin
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>3 then raise exception 'seller cannot read own payout events'; end if;
 if (select count(*) from public.seller_payout_events where seller_id='40000000-0000-0000-0000-000000000001')<>0 then raise exception 'seller can read another seller events'; end if;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false);
do $$ begin
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>3 then raise exception 'admin cannot read payout events'; end if;
end $$;
reset role;
do $$ begin
 if has_table_privilege('anon','public.seller_payout_events','select') then raise exception 'anon can read payout events'; end if;
 if has_table_privilege('authenticated','public.seller_payout_events','insert') then raise exception 'authenticated can insert payout events'; end if;
 if has_table_privilege('authenticated','public.seller_payout_events','update') then raise exception 'authenticated can update payout events'; end if;
 if has_table_privilege('authenticated','public.seller_payout_events','delete') then raise exception 'authenticated can delete payout events'; end if;
 begin
  update public.seller_payout_events set admin_note='tamper' where payout_request_id='60000000-0000-0000-0000-000000000001';
  raise exception 'event update unexpectedly succeeded';
 exception when others then if sqlerrm='event update unexpectedly succeeded' then raise; end if; end;
 begin
  delete from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001';
  raise exception 'event delete unexpectedly succeeded';
 exception when others then if sqlerrm='event delete unexpectedly succeeded' then raise; end if; end;
end $$;
-- Metadata-only changes must not create duplicate lifecycle events.
update public.seller_payout_requests
set admin_note='metadata-only audit annotation'
where id='60000000-0000-0000-0000-000000000001';
do $$ begin
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>3 then
  raise exception 'metadata-only update created an extra payout lifecycle event';
 end if;
end $$;
-- Retrying a paid transition must not create a second journal or event.
set role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.admin_review_seller_payout('60000000-0000-0000-0000-000000000001','mark_paid',null,'BANK-REF-RETRY-01');
  raise exception 'paid payout retry unexpectedly succeeded';
 exception when others then
  if sqlerrm='paid payout retry unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%Only approved payouts can be marked paid%' then raise; end if;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from public.ledger_transactions where reference_type='seller_payout' and reference_id='60000000-0000-0000-0000-000000000001')<>1 then raise exception 'paid retry created a duplicate payout journal'; end if;
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>3 then raise exception 'paid retry created a duplicate event'; end if;
end $$;
-- Exercise the real seller request and cancellation RPCs.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
create temporary table seller_cancel_test as
select public.request_seller_payout(1000,'isolated cancellation test') as payout_id;
select public.cancel_seller_payout_request((select payout_id from seller_cancel_test));
select public.cancel_seller_payout_request('60000000-0000-0000-0000-000000000001');
reset role;
do $$ begin
 if (select r.status from public.seller_payout_requests r join seller_cancel_test t on t.payout_id=r.id)<>'cancelled' then
  raise exception 'seller cancellation RPC did not cancel own requested payout';
 end if;
 if (select count(*) from public.seller_payout_events e join seller_cancel_test t on t.payout_id=e.payout_request_id)<>2 then
  raise exception 'seller request/cancellation did not create exactly two events';
 end if;
 if not exists(select 1 from public.seller_payout_events e join seller_cancel_test t on t.payout_id=e.payout_request_id
   where e.new_status='requested' and e.actor_id='10000000-0000-0000-0000-000000000001') then
  raise exception 'seller request event actor attribution missing';
 end if;
 if (select status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000001')<>'paid' then
  raise exception 'seller cancellation changed an already-paid payout';
 end if;
end $$;
-- Even the disposable database owner cannot truncate the append-only event log.
do $$ begin
 begin
  execute 'truncate table public.seller_payout_events';
  raise exception 'payout event truncate unexpectedly succeeded';
 exception when others then
  if sqlerrm='payout event truncate unexpectedly succeeded' then raise; end if;
  if sqlerrm not like '%Payout audit events are append-only%' then raise; end if;
 end;
end $$;
select 'full-schema payout maker-checker runtime checks passed' as result;

-- Non-admin seller cannot invoke the privileged review RPC, even for a known request.
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.admin_review_seller_payout('60000000-0000-0000-0000-000000000002','approve',null,null);
  raise exception 'seller unexpectedly invoked payout approval';
 exception when others then
  if sqlerrm='seller unexpectedly invoked payout approval' then raise; end if;
  if sqlerrm not like '%Admin permission required%' then raise; end if;
 end;
end $$;
reset role;

-- A reused external transfer reference must roll back the second journal atomically.
insert into public.ledger_accounts(code,name,account_type,currency,seller_id)
values('SELLER-TEST-0002','Seller Two Payable','liability','BDT','40000000-0000-0000-0000-000000000001');
insert into public.ledger_transactions(id,reference_type,reference_id,memo,created_by)
values('51000000-0000-0000-0000-000000000002','test_seed',null,'Balanced disposable seller two payable seed','20000000-0000-0000-0000-000000000001');
insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
select '51000000-0000-0000-0000-000000000002'::uuid,a.id,10000,0 from public.ledger_accounts a where a.code='1000'
union all
select '51000000-0000-0000-0000-000000000002'::uuid,a.id,0,10000 from public.ledger_accounts a where a.seller_id='40000000-0000-0000-0000-000000000001';
insert into public.seller_payout_requests(id,seller_id,amount_minor)
values('60000000-0000-0000-0000-000000000003','40000000-0000-0000-0000-000000000001',5000);
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000003','approve',null,null);
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false);
do $$ begin
 begin
  perform public.admin_review_seller_payout('60000000-0000-0000-0000-000000000003','mark_paid',null,'BANK-REF-0001');
  raise exception 'duplicate transfer reference unexpectedly accepted';
 exception when others then
  if sqlerrm='duplicate transfer reference unexpectedly accepted' then raise; end if;
  if sqlstate<>'23505' then raise; end if;
 end;
end $$;
reset role;
do $$ begin
 if (select status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000003')<>'approved' then
  raise exception 'duplicate transfer reference changed payout status';
 end if;
 if (select count(*) from public.ledger_transactions where reference_type='seller_payout' and reference_id='60000000-0000-0000-0000-000000000003')<>0 then
  raise exception 'duplicate transfer reference left a partial payout journal';
 end if;
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000003')<>2 then
  raise exception 'duplicate transfer reference created an unexpected event';
 end if;
end $$;
select 'extended full-schema payout authorization and duplicate-reference checks passed' as result;
