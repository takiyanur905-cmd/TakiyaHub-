-- Runtime tests for the Staging-specific payout migration draft.
\set ON_ERROR_STOP on

insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000001','test-payout-key-0001',5000,'provider','***1234');

-- Seed the seller's already-earned NET payable so the payout settlement test
-- verifies a real funded liability, not merely a status transition.
insert into public.journal_entries(idempotency_key,source_type,description)
values('fixture-seller-net-earning-5000','seller_earning','Fixture seller NET earnings');
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,0,5000
  from public.journal_entries e
  cross join public.ledger_accounts a
 where e.idempotency_key='fixture-seller-net-earning-5000'
   and a.account_code='seller_payable_00000000000000000000000000000001';
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,5000,0
  from public.journal_entries e
  cross join public.ledger_accounts a
 where e.idempotency_key='fixture-seller-net-earning-5000'
   and a.account_code='cash_clearing';

select id as payout_id from public.payouts
 where idempotency_key='test-payout-key-0001' \gset

-- Finance Admin A approves.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payout(:'payout_id'::uuid,'approved','Approval evidence recorded',null);

-- The same Admin A must not mark the payout paid.
do $$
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
    if v_message <> 'a different finance administrator must confirm an approved payout' then
      raise exception 'TEST FAILED: unexpected rejection: %',v_message;
    end if;
  end;
end $$;

-- Finance Admin B completes the externally evidenced payout.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.admin_review_payout(:'payout_id'::uuid,'paid','Provider transfer verified','https://proof.example/receipt-123');

-- A second settlement must fail and must not create a second journal.
do $$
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
    if v_message <> 'payout is not reviewable' then
      raise exception 'TEST FAILED: unexpected duplicate settlement error: %',v_message;
    end if;
  end;
end $$;

reset role;

do $$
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
end $$;

-- Event records are immutable even for the table owner; ordinary authenticated
-- users have no UPDATE privilege and cannot mutate their own event history.
do $$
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
end $$;

do $$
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
end $$;

-- Rejected payout requires a reason and cannot be paid.
insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000001','test-payout-key-0002',2500,'provider','***5678');
select id as rejected_payout_id from public.payouts
 where idempotency_key='test-payout-key-0002' \gset
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $$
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
    if v_message <> 'invalid payout decision' then
      raise exception 'TEST FAILED: unexpected rejection reason error: %',v_message;
    end if;
  end;
end $$;
select public.admin_review_payout(:'rejected_payout_id'::uuid,'rejected','Seller evidence did not meet requirements',null);
reset role;

do $rejection_check$
declare v_status text; v_reason text;
begin
  select status,rejection_reason into v_status,v_reason from public.payouts
   where idempotency_key='test-payout-key-0002';
  if v_status<>'rejected' or length(v_reason)<5 then
    raise exception 'TEST FAILED: rejection state or reason missing';
  end if;
end $rejection_check$;

-- A pre-existing payout journal key must not be mistaken for this payout's
-- newly posted Seller Payable debit. The settlement must roll back and remain
-- approved until a human reconciles the orphan/mismatched journal.
insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000001','test-payout-key-collision',1000,'provider','***7777');
insert into public.journal_entries(idempotency_key,source_type,description)
values('fixture-seller-net-earning-collision-2000','seller_earning','Collision test NET earnings');
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,0,2000 from public.journal_entries e cross join public.ledger_accounts a
 where e.idempotency_key='fixture-seller-net-earning-collision-2000'
   and a.account_code='seller_payable_00000000000000000000000000000001';
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,2000,0 from public.journal_entries e cross join public.ledger_accounts a
 where e.idempotency_key='fixture-seller-net-earning-collision-2000'
   and a.account_code='cash_clearing';

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payout(
  (select id from public.payouts where idempotency_key='test-payout-key-collision'),
  'approved','Approve collision guard test',null
);
reset role;

insert into public.journal_entries(idempotency_key,source_type,source_id,description)
select 'seller-payout:'||id::text,'wrong_source',id,'Pre-existing mismatched journal key'
  from public.payouts where idempotency_key='test-payout-key-collision';

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
do $$
declare v_message text;
begin
  begin
    perform public.admin_review_payout(
      (select id from public.payouts where idempotency_key='test-payout-key-collision'),
      'paid','Attempt collision settlement','https://proof.example/collision'
    );
    raise exception 'TEST FAILED: pre-existing journal key accepted as payout debit';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'payout journal idempotency key already exists; manual reconciliation required' then
      raise exception 'TEST FAILED: unexpected collision rejection: %',v_message;
    end if;
  end;
end $$;
reset role;

do $$
declare v_status text; v_balance bigint; v_lines int;
begin
  select status into v_status from public.payouts
   where idempotency_key='test-payout-key-collision';
  select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint into v_balance
    from public.journal_lines jl join public.ledger_accounts la on la.id=jl.account_id
   where la.account_code='seller_payable_00000000000000000000000000000001';
  select count(*) into v_lines from public.journal_lines jl
   join public.journal_entries je on je.id=jl.journal_entry_id
   where je.idempotency_key='seller-payout:'||
     (select id::text from public.payouts where idempotency_key='test-payout-key-collision');
  if v_status<>'approved' or v_balance<>2000 or v_lines<>0 then
    raise exception 'TEST FAILED: collision altered payout/ledger status %, balance %, lines %',v_status,v_balance,v_lines;
  end if;
end $$;

-- Refund approval and provider completion must also be performed by different
-- finance administrators.
insert into public.orders(customer_id,seller_id)
values('00000000-0000-0000-0000-000000000001',null);
select id as refund_order_id from public.orders order by id desc limit 1 \gset
insert into public.payments(order_id,amount_paisa)
values(:'refund_order_id'::uuid,5000);
select id as refund_payment_id from public.payments order by id desc limit 1 \gset

-- Refund completion requires the captured payment's original recognition
-- journal. This no-seller fixture credits the full capture to retained clearing.
insert into public.journal_entries(idempotency_key,source_type,source_id,description)
select 'customer-payment:'||p.id::text,'customer_payment',p.id,
       'Fixture original customer payment capture'
  from public.payments p
 where p.id=:'refund_payment_id'::uuid
on conflict(idempotency_key) do nothing;

-- Reuse an already-created capture journal on reruns; only seed its lines
-- when the existing journal is still empty.
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select e.id,a.id,x.debit_paisa,x.credit_paisa
  from public.journal_entries e
  join (values
    ('cash_clearing',5000::bigint,0::bigint),
    ('marketplace_retained_clearing',0::bigint,5000::bigint)
  ) x(account_code,debit_paisa,credit_paisa) on true
  join public.ledger_accounts a on a.account_code=x.account_code
 where e.idempotency_key='customer-payment:'||:'refund_payment_id'::text
   and not exists (
     select 1 from public.journal_lines jl where jl.journal_entry_id=e.id
   );
insert into public.refunds(payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by)
values(:'refund_payment_id'::uuid,'test-refund-key-0001',1200,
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
do $$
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
end $$;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.admin_complete_refund(
  :'refund_id'::uuid,'provider-ref-123','https://proof.example/refund-123',
  'Refund provider transfer confirmed'
);
reset role;

do $$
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
end $$;

-- A pre-existing refund journal key must not be accepted as a new refund
-- posting. Completion must remain approved and leave the ledger untouched.
insert into public.refunds(
  payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by
)
values(
  :'refund_payment_id'::uuid,'test-refund-key-collision',1000,
  'Refund collision guard test','approved',
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000002'
);
insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
select id,'approved','00000000-0000-0000-0000-000000000002',
       'Approved for refund journal collision test'
  from public.refunds where idempotency_key='test-refund-key-collision';
insert into public.journal_entries(idempotency_key,source_type,source_id,description)
select 'refund:'||id::text,'wrong_source',id,'Pre-existing mismatched refund journal key'
  from public.refunds where idempotency_key='test-refund-key-collision';

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
do $$
declare v_message text;
begin
  begin
    perform public.admin_complete_refund(
      (select id from public.refunds where idempotency_key='test-refund-key-collision'),
      'provider-ref-collision','https://proof.example/refund-collision',
      'Attempt refund journal collision'
    );
    raise exception 'TEST FAILED: pre-existing journal key accepted as refund posting';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message <> 'refund journal already exists; manual reconciliation required' then
      raise exception 'TEST FAILED: unexpected refund collision rejection: %',v_message;
    end if;
  end;
end $$;
reset role;

do $$
declare v_status text; v_lines int;
begin
  select status into v_status from public.refunds
   where idempotency_key='test-refund-key-collision';
  select count(*) into v_lines from public.journal_lines jl
   join public.journal_entries je on je.id=jl.journal_entry_id
   where je.idempotency_key='refund:'||
     (select id::text from public.refunds where idempotency_key='test-refund-key-collision');
  if v_status<>'approved' or v_lines<>0 then
    raise exception 'TEST FAILED: refund collision changed status or posted lines %, %',v_status,v_lines;
  end if;
end $$;

\echo 'Staging payout and refund maker-checker runtime tests passed.'

