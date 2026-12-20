-- Runtime tests for the Staging-specific payout migration draft.
\set ON_ERROR_STOP on

insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000001','test-payout-key-0001',5000,'provider','***1234');

select id as payout_id from public.payouts
 where idempotency_key='test-payout-key-0001' \gset

-- Finance Admin A approves.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payout(:'payout_id'::uuid,'approved','Approval evidence recorded',null);

-- The same Admin A must not mark the payout paid.
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
      (select id from public.payouts where idempotency_key='test-payout-key-0001'),
      'paid','Attempt by approving admin','https://proof.example/a'
    );
    raise exception 'TEST FAILED: approving admin settled own payout';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'a different finance administrator must confirm payment' then
      raise exception 'TEST FAILED: unexpected rejection: %',v_message;
    end if;
  end;
end $test$;

-- No seller earnings have been posted in this payout fixture yet; settlement must fail closed.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
      (select id from public.payouts where idempotency_key='test-payout-key-0001'),'paid','No earned balance exists','https://proof.example/receipt-123'
    );
    raise exception 'TEST FAILED: payout exceeded zero seller payable balance';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'seller payable balance is insufficient' then
      raise exception 'TEST FAILED: unexpected insufficient-balance error: %',v_message;
    end if;
  end;
end $test$;

-- Simulate a verified 7,000-paisa seller earning in this isolated payout test.
reset role;
select public.post_journal_entry(
  'test-seller-earning-seed','test_seller_earning',null,
  'Disposable fixture: verified seller earnings',
  jsonb_build_array(
    jsonb_build_object(
      'account_id',(select id from public.ledger_accounts where owner_user_id='00000000-0000-0000-0000-000000000001' and account_type='liability'),
      'debit_paisa',0,'credit_paisa',7000
    ),
    jsonb_build_object(
      'account_id',(select id from public.ledger_accounts where account_code='seller_commission_reversal'),
      'debit_paisa',7000,'credit_paisa',0
    )
  )
);

-- Finance Admin B completes the externally evidenced payout from the earned balance.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.admin_review_payout(:'payout_id'::uuid,'paid','Provider transfer verified','https://proof.example/receipt-123');

-- A second settlement must fail and must not create a second journal.
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
      (select id from public.payouts where idempotency_key='test-payout-key-0001'),
      'paid','Duplicate settlement attempt','https://proof.example/receipt-123'
    );
    raise exception 'TEST FAILED: duplicate settlement succeeded';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'only approved payouts can be marked paid' then
      raise exception 'TEST FAILED: unexpected duplicate settlement error: %',v_message;
    end if;
  end;
end $test$;

reset role;

do $test$
declare v public.payouts%rowtype; n_journals int; n_events int; n_reviews int;
begin
  select * into v from public.payouts where idempotency_key='test-payout-key-0001';
  if v.status<>'paid' or v.approved_by<>'00000000-0000-0000-0000-000000000002'::uuid
     or v.paid_by<>'00000000-0000-0000-0000-000000000003'::uuid
     or v.approved_by=v.paid_by then
    raise exception 'TEST FAILED: payout actor/state evidence incorrect';
  end if;
  select count(*) into n_journals from public.journal_entries
   where idempotency_key='seller-payout:'||v.id::text;
  select count(*) into n_events from public.payout_events where payout_id=v.id;
  select count(*) into n_reviews from public.payout_reviews where payout_id=v.id;
  if n_journals<>1 or n_events<>3 or n_reviews<>2 then
    raise exception 'TEST FAILED: journal/events/reviews counts %, %, %',n_journals,n_events,n_reviews;
  end if;
end $test$;

-- Use a separate seller with zero payable so this negative-path test does not
-- reserve the earnings used by the later refund fixture.
reset role;
insert into public.ledger_accounts(account_code,account_name,account_type,owner_user_id)
values('seller-payable:00000000-0000-0000-0000-000000000004',
       'Zero-balance seller payable','liability',
       '00000000-0000-0000-0000-000000000004');
-- A payout larger than this seller's zero-paisa liability must fail closed.
insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000004','test-payout-key-overspend',2500,'provider','***1234');
select id as overspend_payout_id from public.payouts
 where idempotency_key='test-payout-key-overspend' \gset
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payout(:'overspend_payout_id'::uuid,'approved','Second payout approval',null);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
      (select id from public.payouts where idempotency_key='test-payout-key-overspend'),'paid','Attempt to exceed earned balance','https://proof.example/receipt-overspend'
    );
    raise exception 'TEST FAILED: payout exceeded remaining seller payable';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'seller payable balance is insufficient' then
      raise exception 'TEST FAILED: unexpected overspend rejection: %',v_message;
    end if;
  end;
end $test$;

reset role;
do $test$
declare v_balance bigint;
begin
  select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint into v_balance
    from public.journal_lines jl
    where jl.account_id=(select id from public.ledger_accounts
      where owner_user_id='00000000-0000-0000-0000-000000000001' and account_type='liability');
  if v_balance<>2000 then
    raise exception 'TEST FAILED: seller payable should remain 2,000 paisa, got %',v_balance;
  end if;
  if (select status from public.payouts where id=(select id from public.payouts where idempotency_key='test-payout-key-overspend'))<>'approved' then
    raise exception 'TEST FAILED: rejected overspend must leave payout approved';
  end if;
end $test$;

-- Event records are immutable even for the table owner; ordinary authenticated
-- users have no UPDATE privilege and cannot mutate their own event history.
do $test$
declare v_id uuid; v_message text;
begin
  select id into v_id from public.payout_events
   where payout_id=(select id from public.payouts where idempotency_key='test-payout-key-0001')
   order by occurred_at desc limit 1;
  begin
    update public.payout_events set new_status='tampered' where id=v_id;
    raise exception 'TEST FAILED: payout event update succeeded';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'Payout events are append-only' then
      raise exception 'TEST FAILED: unexpected event mutation error: %',v_message;
    end if;
  end;
end $test$;

do $test$
declare v_message text;
begin
  begin
    truncate public.payout_events;
    raise exception 'TEST FAILED: payout event truncate succeeded';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'Payout events are append-only' then
      raise exception 'TEST FAILED: unexpected truncate error: %',v_message;
    end if;
  end;
end $test$;

-- Rejected payout requires a reason and cannot be paid.
insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000001','test-payout-key-0002',2500,'provider','***5678');
select id as rejected_payout_id from public.payouts
 where idempotency_key='test-payout-key-0002' \gset
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
      (select id from public.payouts where idempotency_key='test-payout-key-0002'),
      'rejected','bad',''
    );
    raise exception 'TEST FAILED: short rejection reason accepted';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'invalid payout decision or reason' then
      raise exception 'TEST FAILED: unexpected rejection reason error: %',v_message;
    end if;
  end;
end $test$;
select public.admin_review_payout(:'rejected_payout_id'::uuid,'rejected','Seller evidence did not meet requirements',null);
reset role;

do $test$
declare v_status text; v_reason text;
begin
  select status,rejection_reason into v_status,v_reason from public.payouts
   where idempotency_key='test-payout-key-0002';
  if v_status<>'rejected' or length(v_reason)<5 then
    raise exception 'TEST FAILED: rejection state or reason missing';
  end if;
end $test$;

-- Refund approval and provider completion must also be performed by different
-- finance administrators.
insert into public.orders(customer_id,seller_id,subtotal_paisa,total_paisa)
values('00000000-0000-0000-0000-000000000001',
       '00000000-0000-0000-0000-000000000001',5000,5000);
select id as refund_order_id from public.orders order by id desc limit 1 \gset
insert into public.payments(order_id,provider,idempotency_key,amount_paisa)
values(:'refund_order_id'::uuid,'test-provider','test-refund-payment-0001',5000);
insert into public.commissions(order_id,seller_id,amount_paisa,rate_bps,status)
values(:'refund_order_id'::uuid,'00000000-0000-0000-0000-000000000001',1000,2000,'approved');
select id as refund_payment_id from public.payments order by id desc limit 1 \gset
insert into public.refunds(payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by)
values(:'refund_payment_id'::uuid,'test-refund-key-0001',1000,
       'Customer requested refund','approved',
       '00000000-0000-0000-0000-000000000001',
       '00000000-0000-0000-0000-000000000002');
select id as refund_id from public.refunds
 where idempotency_key='test-refund-key-0001' \gset

insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
values(:'refund_id'::uuid,'approved',
       '00000000-0000-0000-0000-000000000002',
       'Approved by finance administrator');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $test$
declare v_message text;
begin
  begin
    perform public.admin_complete_refund(
      (select id from public.refunds where idempotency_key='test-refund-key-0001'),
      'provider-ref-123','https://proof.example/refund-123','Refund proof verified'
    );
    raise exception 'TEST FAILED: refund approver completed own refund';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'a different finance administrator must complete the refund' then
      raise exception 'TEST FAILED: unexpected refund separation error: %',v_message;
    end if;
  end;
end $test$;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.admin_complete_refund(
  :'refund_id'::uuid,'provider-ref-123','https://proof.example/refund-123',
  'Refund provider transfer confirmed'
);
reset role;

do $test$
declare v public.refunds%rowtype; n int;
begin
  select * into v from public.refunds where idempotency_key='test-refund-key-0001';
  if v.status<>'completed'
     or v.approved_by<>'00000000-0000-0000-0000-000000000002'::uuid
     or v.completed_by<>'00000000-0000-0000-0000-000000000003'::uuid
     or v.completed_by=v.approved_by or v.completed_at is null then
    raise exception 'TEST FAILED: refund actor/state evidence incorrect';
  end if;
  select count(*) into n from public.journal_entries
   where idempotency_key='refund:'||v.id::text;
  if n<>1 then raise exception 'TEST FAILED: refund journal missing or duplicated'; end if;
end $test$;

-- Second partial refund is 30% of the same captured payment. The cumulative
-- commission target is 500 paisa, so this refund must post only the 300 delta.
insert into public.refunds(payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by)
values(:'refund_payment_id'::uuid,'test-refund-key-0002',1500,
       'Second partial refund','approved',
       '00000000-0000-0000-0000-000000000001',
       '00000000-0000-0000-0000-000000000002');
insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
select id,'approved','00000000-0000-0000-0000-000000000002',
       'Second partial refund approved'
  from public.refunds where idempotency_key='test-refund-key-0002';

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.admin_complete_refund(
  (select id from public.refunds where idempotency_key='test-refund-key-0002'),
  'provider-ref-456','https://proof.example/refund-456',
  'Second partial refund provider transfer confirmed'
);
reset role;

do $test$
declare v_comm uuid; v_total bigint; v_first bigint; v_second bigint; v_journal bigint;
begin
  select id into v_comm from public.commissions
   where order_id=(select order_id from public.payments where idempotency_key='test-refund-payment-0001')
     and seller_id='00000000-0000-0000-0000-000000000001';
  select coalesce(sum(amount_paisa),0) into v_total
    from public.commission_adjustments where commission_id=v_comm;
  select amount_paisa into v_first from public.commission_adjustments
   where commission_id=v_comm
     and refund_id=(select id from public.refunds where idempotency_key='test-refund-key-0001');
  select amount_paisa into v_second from public.commission_adjustments
   where commission_id=v_comm
     and refund_id=(select id from public.refunds where idempotency_key='test-refund-key-0002');
  select coalesce(sum(jl.debit_paisa),0) into v_journal
    from public.journal_lines jl
    join public.journal_entries je on je.id=jl.journal_entry_id
   where je.source_type='commission_refund'
     and je.source_id in (select id from public.refunds where idempotency_key in ('test-refund-key-0001','test-refund-key-0002'));
  if v_first<>200 or v_second<>300 or v_total<>500 or v_journal<>500 then
    raise exception 'TEST FAILED: expected commission deltas 200+300=500; got first %, second %, total %, journal %',
      v_first,v_second,v_total,v_journal;
  end if;
end $test$;

\echo 'Staging payout and refund maker-checker runtime tests passed.'

