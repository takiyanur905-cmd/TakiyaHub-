\set ON_ERROR_STOP on
insert into public.profiles(id,role) values
 ('10000000-0000-0000-0000-000000000001','seller'),
 ('20000000-0000-0000-0000-000000000001','admin'),
 ('30000000-0000-0000-0000-000000000001','admin'),
 ('40000000-0000-0000-0000-000000000001','seller'),
 ('20000000-0000-0000-0000-000000000002','admin');
insert into public.ledger_accounts(id,seller_id,account_type,currency)
values ('50000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','liability','BDT');
insert into public.ledger_accounts(id,code,account_type,currency)
values ('50000000-0000-0000-0000-000000000002','1000','asset','BDT');
insert into public.ledger_transactions(id,reference_type,reference_id,memo,created_by)
values ('51000000-0000-0000-0000-000000000001','test_seed',null,'Disposable seller payable seed','20000000-0000-0000-0000-000000000001');
insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
values ('51000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001',0,25000);
insert into public.seller_payout_requests(id,seller_id,amount_minor)
values ('60000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',10000);
do $$ begin
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>1 then raise exception 'initial event missing/duplicated'; end if;
end $$;
do $$ begin
 begin
  insert into public.seller_payout_requests(id,seller_id,amount_minor)
  values ('60000000-0000-0000-0000-000000000009','10000000-0000-0000-0000-000000000001',1000);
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
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001')<>3 then raise exception 'expected 3 lifecycle events'; end if;
 if (select count(*) from public.ledger_transactions where reference_id='60000000-0000-0000-0000-000000000001')<>1 then raise exception 'expected one payout journal'; end if;
 if (select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000001' and new_status='paid')<>1 then raise exception 'paid event duplicated'; end if;
end $$;
-- A second seller cannot cancel Seller A's payout request; its owner can.
insert into public.seller_payout_requests(id,seller_id,amount_minor)
values ('60000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001',3000);
set role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',false);
do $$ begin
 if public.cancel_seller_payout_request('60000000-0000-0000-0000-000000000003') then
  raise exception 'Seller B cancelled Seller A payout request';
 end if;
end $$;
reset role;
do $$ begin
 if (select status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000003')<>'requested' then
  raise exception 'Cross-seller cancellation changed payout request status';
 end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
do $$ begin
 if not public.cancel_seller_payout_request('60000000-0000-0000-0000-000000000003') then
  raise exception 'Seller A could not cancel own requested payout';
 end if;
end $$;
reset role;
do $$ begin
 if (select status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000003')<>'cancelled' then
  raise exception 'Own payout cancellation was not persisted';
 end if;
end $$;

insert into public.seller_payout_requests(id,seller_id,amount_minor)
values ('60000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',5000);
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
 if (select count(*) from public.seller_payout_events where seller_id='40000000-0000-0000-0000-000000000001')<>0 then raise exception 'seller can read other seller events'; end if;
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
select 'isolated payout maker-checker runtime checks passed' as result;
