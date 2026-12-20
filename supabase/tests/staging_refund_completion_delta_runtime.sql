-- Staging refund-completion integration regression.
-- Runs only after staging_payout_maker_checker_fixture.sql and the
-- Staging refund draft have been applied to disposable PostgreSQL.

begin;

insert into public.orders(id,customer_id,seller_id)
values(
 '10000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000001'
);

insert into public.payments(id,order_id,amount_paisa)
values(
 '20000000-0000-0000-0000-000000000001',
 '10000000-0000-0000-0000-000000000001',
 10000
);

insert into public.commissions(id,order_id,seller_id,amount_paisa,status)
values(
 '30000000-0000-0000-0000-000000000001',
 '10000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000001',
 1000,'approved'
);

-- Seed the seller's already-earned 1,000-paisa liability. Two 20% refunds
-- must reverse only 400 paisa from this same payable balance.
select public.post_journal_entry(
 'fixture-seller-earning-refund','seller_earning',
 '30000000-0000-0000-0000-000000000001',
 'Disposable fixture: seller earning before partial refunds',
 jsonb_build_array(
   jsonb_build_object('account_id',(select id from public.ledger_accounts where account_code='seller_commission_reversal'),'debit_paisa',1000,'credit_paisa',0),
   jsonb_build_object('account_id',(select id from public.ledger_accounts where account_code='seller-payable:00000000-0000-0000-0000-000000000001'),'debit_paisa',0,'credit_paisa',1000)
 )
);

-- Simulate the refund liability created when the customer refund was approved.
-- Provider completion must consume this liability rather than create a negative one.
select public.post_journal_entry(
 'fixture-refund-liability-seed','refund_approval',null,
 'Disposable fixture: approved customer refund liability',
 jsonb_build_array(
   jsonb_build_object('account_id',(select id from public.ledger_accounts where account_code='cash_clearing'),'debit_paisa',4000,'credit_paisa',0),
   jsonb_build_object('account_id',(select id from public.ledger_accounts where account_code='refunds_payable'),'debit_paisa',0,'credit_paisa',4000)
 )
);

insert into public.refunds(
 id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by
)
values
(
 '40000000-0000-0000-0000-000000000001',
 '20000000-0000-0000-0000-000000000001',
 'refund-first-20',2000,'first partial refund','approved',
 '00000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000002'
),
(
 '40000000-0000-0000-0000-000000000002',
 '20000000-0000-0000-0000-000000000001',
 'refund-second-20',2000,'second partial refund','approved',
 '00000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000002'
);

insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
values
(
 '40000000-0000-0000-0000-000000000001','approved',
 '00000000-0000-0000-0000-000000000002','approved by finance admin'
),
(
 '40000000-0000-0000-0000-000000000002','approved',
 '00000000-0000-0000-0000-000000000002','approved by finance admin'
);

-- Same approver cannot also confirm provider completion.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$
begin
  begin
    perform public.admin_complete_refund(
      '40000000-0000-0000-0000-000000000001',
      'provider-ref-001','https://proof.example/refund-1','provider confirmed'
    );
    raise exception 'same finance admin unexpectedly completed refund';
  exception when others then
    if sqlerrm not like '%a different finance administrator must complete the refund%' then
      raise;
    end if;
  end;
end $$;

-- Different finance admin completes the first partial refund.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);

-- A 900-paisa open payout reserves most of the 1,000-paisa seller balance.
-- A 200-paisa refund commission reversal must not consume that reservation.
insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
values('00000000-0000-0000-0000-000000000001',
       'test-refund-reserved-payout',900,'provider','***9000');
do $test$
declare v_message text;
begin
  begin
    perform public.admin_complete_refund(
      '40000000-0000-0000-0000-000000000001',
      'provider-ref-001','https://proof.example/refund-1','provider confirmed'
    );
    raise exception 'TEST FAILED: refund consumed seller earnings reserved for payout';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message<>'seller payable balance is reserved for pending payouts' then
      raise exception 'TEST FAILED: unexpected payout-reservation error: %',v_message;
    end if;
  end;
end
$test$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.admin_review_payout(
  (select id from public.payouts where idempotency_key='test-refund-reserved-payout'),
  'rejected','Release test reservation after refund guard assertion',null
);
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);

select public.admin_complete_refund(
 '40000000-0000-0000-0000-000000000001',
 'provider-ref-001','https://proof.example/refund-1','provider confirmed'
);

-- Second refund: cumulative target is 400, prior adjustment is 200,
-- therefore the second adjustment and journal must be 200 (not 400).
select public.admin_complete_refund(
 '40000000-0000-0000-0000-000000000002',
 'provider-ref-002','https://proof.example/refund-2','provider confirmed'
);

do $$
declare
  v_total bigint;
  v_count integer;
  v_journal_total bigint;
  v_unbalanced integer;
  v_seller_balance bigint;
begin
  select coalesce(sum(amount_paisa),0),count(*)
    into v_total,v_count
    from public.commission_adjustments
   where commission_id='30000000-0000-0000-0000-000000000001';

  if v_total<>400 or v_count<>2 then
    raise exception 'expected two delta adjustments totaling 400, got total %, count %',v_total,v_count;
  end if;

  select coalesce(sum(jl.debit_paisa),0)
    into v_journal_total
    from public.journal_entries je
    join public.journal_lines jl on jl.journal_entry_id=je.id
   where je.idempotency_key in (
     'refund-commission:40000000-0000-0000-0000-000000000001',
     'refund-commission:40000000-0000-0000-0000-000000000002'
   );

  if v_journal_total<>400 then
    raise exception 'expected commission reversal journal debit 400, got %',v_journal_total;
  end if;

  select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint
    into v_seller_balance
    from public.journal_lines jl
   where jl.account_id=(select id from public.ledger_accounts
     where account_code='seller-payable:00000000-0000-0000-0000-000000000001');
  if v_seller_balance<>600 then
    raise exception 'expected seller payable to fall from 1,000 to 600 paisa after refunds, got %',v_seller_balance;
  end if;

  select count(*) into v_unbalanced
    from public.journal_entries je
    join public.journal_lines jl on jl.journal_entry_id=je.id
   where je.idempotency_key like 'refund%'
   group by je.id
  having sum(jl.debit_paisa)<>sum(jl.credit_paisa);

  if coalesce(v_unbalanced,0)<>0 then
    raise exception 'refund journal entries are unbalanced';
  end if;

  if exists(
    select 1 from public.refunds
     where id in (
       '40000000-0000-0000-0000-000000000001',
       '40000000-0000-0000-0000-000000000002'
     ) and status<>'completed'
  ) then
    raise exception 'both refunds should be completed';
  end if;

  if exists(
    select 1 from public.refunds
     where id in (
       '40000000-0000-0000-0000-000000000001',
       '40000000-0000-0000-0000-000000000002'
     ) and (completed_by is distinct from '00000000-0000-0000-0000-000000000003'::uuid
            or completed_at is null)
  ) then
    raise exception 'refund completion actor and timestamp must be recorded';
  end if;
end $$;

-- A completed refund cannot be posted again; no second journal or adjustment.
do $$
declare
  before_count integer;
  after_count integer;
begin
  select count(*) into before_count from public.journal_entries;
  begin
    perform public.admin_complete_refund(
      '40000000-0000-0000-0000-000000000002',
      'provider-ref-002','https://proof.example/refund-2','retry'
    );
    raise exception 'completed refund unexpectedly accepted a second completion';
  exception when others then
    if sqlerrm not like '%refund is not ready for provider confirmation%' then
      raise;
    end if;
  end;
  select count(*) into after_count from public.journal_entries;
  if before_count<>after_count then
    raise exception 'retry created additional journal entries';
  end if;
end $$;

rollback;
select 'Staging refund delta + maker-checker integration test passed' as result;
