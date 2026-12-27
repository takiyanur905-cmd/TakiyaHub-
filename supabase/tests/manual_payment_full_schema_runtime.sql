\set ON_ERROR_STOP on
-- Disposable full canonical-schema integration only. Uses the real
-- record_verified_order_payment() function and real ledger tables.
insert into auth.users(id,raw_user_meta_data) values
 ('8f000000-0000-0000-0000-000000000001','{"display_name":"Manual Payment Seller"}'),
 ('8f000000-0000-0000-0000-000000000002','{"display_name":"Manual Payment Customer"}'),
 ('8f000000-0000-0000-0000-000000000003','{"display_name":"Manual Payment Admin"}');

update public.profiles set role='seller'::public.account_role
 where id='8f000000-0000-0000-0000-000000000001';
update public.profiles set role='admin'::public.account_role
 where id='8f000000-0000-0000-0000-000000000003';

insert into public.products(
 id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status
) values (
 '8f000000-0000-0000-0000-000000000010',
 '8f000000-0000-0000-0000-000000000001',
 'Manual payment integration test','manual-payment-integration-test',
 'Integration fixture product summary','Integration fixture product description',
 'test',12500,'BDT','service','published'
);

insert into public.orders(
 id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor
) values
 ('8f000000-0000-0000-0000-000000000020',
  '8f000000-0000-0000-0000-000000000002','pending_payment','BDT',12500,0,12500),
 ('8f000000-0000-0000-0000-000000000021',
  '8f000000-0000-0000-0000-000000000002','pending_payment','BDT',7000,0,7000);

insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor,delivery_type_snapshot
) values (
 '8f000000-0000-0000-0000-000000000020',
 '8f000000-0000-0000-0000-000000000010',
 '8f000000-0000-0000-0000-000000000001',
 'Manual payment integration test',12500,1,12500,'service'
);

update public.manual_payment_provider_settings
   set enabled=true,account_type='pra',recipient_name='CI Approved PRA',
       account_number_ciphertext='ci-only-encrypted-account-placeholder-000000',
       approval_reference='CI-ONLY-PROVIDER-APPROVAL',approved_at=now()
 where provider='bkash';

-- Run fixture assertions as the disposable database owner; emulate the server role claim.
select set_config('request.jwt.claim.role','service_role',false);

create temporary table manual_payment_result(submission_id uuid,payment_id uuid);
insert into manual_payment_result(submission_id)
select public.submit_manual_payment_claim(
 '8f000000-0000-0000-0000-000000000020',
 '8f000000-0000-0000-0000-000000000002',
 'bkash','CI-LEDGER-INTEGRATION-0001',null,12500,now()
);

update manual_payment_result
set payment_id=public.finalize_manual_payment_review(
 submission_id,'approve','CI verified against isolated provider statement',true,12500,
 '8f000000-0000-0000-0000-000000000003'
);

-- The manual finalizer must call the actual Seller NET accounting RPC with the
-- full captured amount, not a test double or a zero-valued commission argument.
do $$
declare v_payment uuid; v_submission uuid; v_tx uuid; v_seller_account uuid;
        v_credit bigint; v_count integer;
begin
 select submission_id,payment_id into v_submission,v_payment from manual_payment_result;
 if v_payment is null then raise exception 'manual review returned no payment ID'; end if;
 if (select status from public.orders where id='8f000000-0000-0000-0000-000000000020')<>'paid' then
   raise exception 'real ledger RPC did not mark order paid';
 end if;
 if (select commission_minor from public.orders where id='8f000000-0000-0000-0000-000000000020')<>12500 then
   raise exception 'real ledger RPC did not record full Seller NET';
 end if;
 select count(*) into v_count from public.payment_records
  where id=v_payment and provider='manual_bkash'
    and provider_reference='CI-LEDGER-INTEGRATION-0001'
    and amount_minor=12500 and status='verified';
 if v_count<>1 then raise exception 'real payment record missing or mismatched'; end if;
 select id into v_tx from public.ledger_transactions
  where reference_type='order_payment'
    and reference_id='8f000000-0000-0000-0000-000000000020';
 if v_tx is null or not public.ledger_transaction_is_balanced(v_tx) then
   raise exception 'real balanced payment journal missing'; end if;
 select id into v_seller_account from public.ledger_accounts
  where seller_id='8f000000-0000-0000-0000-000000000001'
    and account_type='liability' and currency='BDT' and is_active;
 select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_credit
  from public.ledger_entries where account_id=v_seller_account;
 if v_credit<>12500 then raise exception 'Seller NET ledger credit expected 12500, got %',v_credit; end if;
 select count(*) into v_count from public.manual_payment_audit_events
  where submission_id=v_submission and event_type='approved';
 if v_count<>1 then raise exception 'approval audit event missing or duplicated'; end if;
 if (select status from public.manual_payment_submissions where id=v_submission)<>'approved' then
   raise exception 'submission was not approved'; end if;
end $$;

-- Exact retry must return the same payment row without a second journal.
do $$
declare v_retry uuid; v_payment uuid; v_count integer;
begin
 select submission_id,payment_id into v_retry,v_payment from manual_payment_result;
 v_retry:=public.finalize_manual_payment_review(
   v_retry,'approve','idempotent retry',true,12500,
   '8f000000-0000-0000-0000-000000000003'
 );
 if v_retry is distinct from v_payment then raise exception 'retry returned a different payment ID'; end if;
 select count(*) into v_count from public.ledger_transactions
  where reference_type='order_payment'
    and reference_id='8f000000-0000-0000-0000-000000000020';
 if v_count<>1 then raise exception 'retry duplicated the real ledger journal'; end if;
end $$;

-- The real ledger RPC rejects an order without line items. The enclosing
-- manual-review transaction must roll back payment, status, and audit writes.
create temporary table manual_payment_rollback(submission_id uuid);
insert into manual_payment_rollback
select public.submit_manual_payment_claim(
 '8f000000-0000-0000-0000-000000000021',
 '8f000000-0000-0000-0000-000000000002',
 'bkash','CI-LEDGER-ROLLBACK-0001',null,7000,now()
);
do $$
declare v_id uuid; v_failed boolean:=false; v_count integer;
begin
 select submission_id into v_id from manual_payment_rollback;
 begin
   perform public.finalize_manual_payment_review(
     v_id,'approve','expected no-line-item failure',true,7000,
     '8f000000-0000-0000-0000-000000000003'
   );
 exception when others then
   if sqlerrm not like '%Order has no seller line items%' then raise; end if;
   v_failed:=true;
 end;
 if not v_failed then raise exception 'real ledger RPC unexpectedly accepted order without items'; end if;
 if (select status from public.manual_payment_submissions where id=v_id)<>'submitted' then
   raise exception 'ledger failure did not roll back submission approval'; end if;
 if (select status from public.orders where id='8f000000-0000-0000-0000-000000000021')<>'pending_payment' then
   raise exception 'ledger failure changed order status'; end if;
 select count(*) into v_count from public.payment_records
  where provider='manual_bkash' and provider_reference='CI-LEDGER-ROLLBACK-0001';
 if v_count<>0 then raise exception 'ledger failure left a payment record'; end if;
 select count(*) into v_count from public.manual_payment_audit_events
  where submission_id=v_id and event_type='approved';
 if v_count<>0 then raise exception 'ledger failure left an approval audit event'; end if;
end $$;

select 'full-schema manual payment / real ledger integration passed' as result;
