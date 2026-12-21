-- Staging refund-completion integration regression.
-- Runs only after staging_payout_maker_checker_fixture.sql and the
-- Staging refund draft have been applied to disposable PostgreSQL.

begin;

-- The integrated Seller NET job runs a prior payment fixture that already
-- contributes 2,000 paisa to retained clearing; the isolated Staging job does not.
-- Capture the starting balance so this refund test asserts only its own delta.
create temporary table refund_retained_baseline on commit drop as
select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)::bigint as balance_paisa
  from public.journal_lines jl
  join public.ledger_accounts la on la.id=jl.account_id
 where la.account_code='marketplace_retained_clearing';

-- Use a dedicated seller so prior NET payment/payout fixtures cannot contaminate this debt test.
insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000000005'),
 ('00000000-0000-0000-0000-000000000006') on conflict do nothing;

insert into public.user_roles(user_id,role)
values('00000000-0000-0000-0000-000000000006','finance_admin')
on conflict do nothing;
insert into public.orders(id,customer_id,seller_id,commission_paisa)
values(
 '10000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000005',
 1000
);

insert into public.payments(id,order_id,amount_paisa)
values(
 '20000000-0000-0000-0000-000000000001',
 '10000000-0000-0000-0000-000000000001',
 10000
);

insert into public.affiliate_clicks(id) values ('71000000-0000-0000-0000-000000000001');
insert into public.affiliate_programs(id) values ('72000000-0000-0000-0000-000000000001');
insert into public.affiliate_commissions(
  id,order_id,click_id,program_id,referrer_user_id,amount_paisa,rate_bps,status
) values (
  '73000000-0000-0000-0000-000000000001',
  '10000000-0000-0000-0000-000000000001',
  '71000000-0000-0000-0000-000000000001',
  '72000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001',
  500,500,'approved'
);

insert into public.commissions(id,order_id,seller_id,amount_paisa,status)
values(
 '30000000-0000-0000-0000-000000000001',
 '10000000-0000-0000-0000-000000000001',
 '00000000-0000-0000-0000-000000000005',
 1000,'approved'
);

-- Model the seller having earned 1,000 and already withdrawn all 1,000.
-- Refunds below must therefore create a -400 seller payable debit balance.
-- Seed the helper call as a finance admin, matching the production authorization contract.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
-- Refund completion creates/reuses the seller payable account through the helper.
select public.ensure_seller_payable_account('00000000-0000-0000-0000-000000000005');

-- Seed the complete original payment recognition journal. Refund completion
-- must verify this exact captured-gross / seller-NET / retained-liability split.
insert into public.journal_entries(
  idempotency_key,source_type,source_id,description,posted_by
) values (
  'customer-payment:20000000-0000-0000-0000-000000000001',
  'customer_payment','20000000-0000-0000-0000-000000000001',
  'Original captured payment recognition',
  '00000000-0000-0000-0000-000000000002'
);
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select je.id,la.id,x.debit,x.credit
from (values
 ('cash_clearing',10000::bigint,0::bigint),
 ('seller_payable_00000000000000000000000000000005',0::bigint,1000::bigint),
 ('marketplace_retained_clearing',0::bigint,9000::bigint)
) x(account_code,debit,credit)
join public.journal_entries je
  on je.idempotency_key='customer-payment:20000000-0000-0000-0000-000000000001'
join public.ledger_accounts la on la.account_code=x.account_code;

insert into public.journal_entries(idempotency_key,source_type,description)
values ('fixture-seller-net-paid','fixture','Seller already withdrew the NET earning');
insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
select je.id,la.id,x.debit,x.credit
from (values
 ('fixture-seller-net-paid','seller_payable_00000000000000000000000000000005',1000::bigint,0::bigint),
 ('fixture-seller-net-paid','cash_clearing',0::bigint,1000::bigint)
) x(entry_key,account_code,debit,credit)
join public.journal_entries je on je.idempotency_key=x.entry_key
join public.ledger_accounts la on la.account_code=x.account_code;


insert into public.refunds(
 id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by
)
values
(
 '40000000-0000-0000-0000-000000000001',
 '20000000-0000-0000-0000-000000000001',
 'refund-first-20',2000,'first partial refund','requested',
 '00000000-0000-0000-0000-000000000001',
 null
),
(
 '40000000-0000-0000-0000-000000000002',
 '20000000-0000-0000-0000-000000000001',
 'refund-second-20',2000,'second partial refund','requested',
 '00000000-0000-0000-0000-000000000001',
 null
);

-- Client roles must not retain direct mutation or TRUNCATE privileges.
do $$
declare
  v_table text;
  v_priv text;
begin
  foreach v_table in array array['public.refunds','public.refund_reviews','public.affiliate_commissions','public.affiliate_commission_adjustments'] loop
    foreach v_priv in array array['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] loop
      if has_table_privilege('anon',v_table,v_priv)
         or has_table_privilege('authenticated',v_table,v_priv) then
        raise exception 'client role retains % on %',v_priv,v_table;
      end if;
    end loop;
    if has_table_privilege('anon',v_table,'SELECT')
       or not has_table_privilege('authenticated',v_table,'SELECT') then
      raise exception 'unexpected client SELECT privilege on %',v_table;
    end if;
  end loop;
  if has_table_privilege('anon','public.orders','TRUNCATE')
     or has_table_privilege('authenticated','public.orders','TRUNCATE')
     or has_table_privilege('anon','public.orders','TRIGGER')
     or has_table_privilege('authenticated','public.orders','TRIGGER')
     or has_table_privilege('anon','public.orders','REFERENCES')
     or has_table_privilege('authenticated','public.orders','REFERENCES') then
    raise exception 'client roles retain global table privileges that bypass/alter RLS';
  end if;
end $$;

-- Non-admin cannot approve a refund; finance admin approval is recorded through RPC.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
begin
  begin
    perform public.admin_review_refund(
      '40000000-0000-0000-0000-000000000001','approved','unauthorized approval attempt'
    );
    raise exception 'non-admin unexpectedly approved refund';
  exception when others then
    if sqlerrm not like '%finance administrator required%' then raise; end if;
  end;
end $$;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.admin_review_refund('40000000-0000-0000-0000-000000000001','approved','approved by finance admin');
select public.admin_review_refund('40000000-0000-0000-0000-000000000002','approved','approved by finance admin');

-- RLS exposes refunds only to the requester/finance admins and reviews only to finance admins.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
do $$
declare v_refunds integer; v_reviews integer;
begin
  select count(*) into v_refunds from public.refunds;
  select count(*) into v_reviews from public.refund_reviews;
  if v_refunds<>2 or v_reviews<>0 then
    raise exception 'requester RLS visibility mismatch: refunds %, reviews %',v_refunds,v_reviews;
  end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $$
declare v_refunds integer; v_reviews integer;
begin
  select count(*) into v_refunds from public.refunds;
  select count(*) into v_reviews from public.refund_reviews;
  if v_refunds<2 or v_reviews<>2 then
    raise exception 'finance-admin RLS visibility mismatch: refunds %, reviews %',v_refunds,v_reviews;
  end if;
end $$;
reset role;

-- A second approval decision for the same refund is rejected after the state transition.
do $$
begin
  begin
    perform public.admin_review_refund(
      '40000000-0000-0000-0000-000000000001','approved','duplicate approval attempt'
    );
    raise exception 'duplicate refund approval unexpectedly succeeded';
  exception when others then
    if sqlerrm not like '%refund is not awaiting review%' then raise; end if;
  end;
end $$;


-- A finance administrator who requested a refund cannot approve their own request.
insert into public.refunds(
 id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by
) values (
 '40000000-0000-0000-0000-000000000005',
 '20000000-0000-0000-0000-000000000001',
 'refund-requester-is-admin',100,'requester self-approval test','requested',
 '00000000-0000-0000-0000-000000000006'
);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
do $$
begin
  begin
    perform public.admin_review_refund(
      '40000000-0000-0000-0000-000000000005','approved','self approval attempt'
    );
    raise exception 'refund requester unexpectedly approved own refund';
  exception when others then
    if sqlerrm not like '%requester cannot approve own refund%' then raise; end if;
  end;
end $$;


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

-- Affiliate commissions and their refund adjustments follow the same owner/admin RLS.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
do $$
declare v_commissions integer; v_adjustments integer;
begin
  select count(*) into v_commissions from public.affiliate_commissions;
  select count(*) into v_adjustments from public.affiliate_commission_adjustments;
  if v_commissions<>1 or v_adjustments<>2 then
    raise exception 'affiliate referrer RLS visibility mismatch: commissions %, adjustments %',v_commissions,v_adjustments;
  end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',false);
do $$
declare v_commissions integer; v_adjustments integer;
begin
  select count(*) into v_commissions from public.affiliate_commissions;
  select count(*) into v_adjustments from public.affiliate_commission_adjustments;
  if v_commissions<>0 or v_adjustments<>0 then
    raise exception 'non-referrer seller must not see affiliate ledger rows';
  end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
do $$
declare v_commissions integer; v_adjustments integer;
begin
  select count(*) into v_commissions from public.affiliate_commissions;
  select count(*) into v_adjustments from public.affiliate_commission_adjustments;
  if v_commissions<>1 or v_adjustments<>2 then
    raise exception 'finance-admin affiliate RLS visibility mismatch';
  end if;
end $$;
reset role;

-- Match the live positive-amount CHECK constraint. A zero-value row must
-- be rejected by the database before the completion RPC can ever see it.
do $$
begin
  begin
    insert into public.refunds(
      id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by
    ) values (
      '40000000-0000-0000-0000-000000000003',
      '20000000-0000-0000-0000-000000000001',
      'refund-zero-amount',0,'zero amount constraint test','requested',
      '00000000-0000-0000-0000-000000000001'
    );
    raise exception 'zero-value refund row unexpectedly passed the database constraint';
  exception when check_violation then
    null;
  end;
end $$;

-- Reject cumulative over-refund before any ledger posting.
insert into public.refunds(
 id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by,approved_by
) values (
 '40000000-0000-0000-0000-000000000004',
 '20000000-0000-0000-0000-000000000001',
 'refund-over-payment-cap',7000,'over payment cap negative test','requested',
 '00000000-0000-0000-0000-000000000001',
 null
);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.admin_review_refund('40000000-0000-0000-0000-000000000004','approved','approved test');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);

do $$
declare v_message text;
begin
  begin
    perform public.admin_complete_refund(
      '40000000-0000-0000-0000-000000000004',
      'provider-ref-over','https://proof.example/refund-over','over refund test'
    );
    raise exception 'cumulative refund above captured payment unexpectedly completed';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message <> 'cumulative completed refunds cannot exceed the captured payment amount' then
      raise exception 'unexpected over-refund rejection: %',v_message;
    end if;
  end;
end $$;

select la.account_code, sum(jl.credit_paisa-jl.debit_paisa)::bigint as net_balance_paisa
  from public.ledger_accounts la
  join public.journal_lines jl on jl.account_id=la.id
 where la.account_code like 'seller_payable_%'
 group by la.account_code;


do $$
declare
  v_total bigint;
  v_count integer;
  v_journal_total bigint;
  v_unbalanced integer;
begin
  select coalesce(sum(amount_paisa),0),count(*)
    into v_total,v_count
    from public.commission_adjustments
   where commission_id='30000000-0000-0000-0000-000000000001';

  if (select coalesce(sum(amount_paisa),0)
        from public.affiliate_commission_adjustments
       where commission_id='73000000-0000-0000-0000-000000000001')<>200
     or (select count(*) from public.affiliate_commission_adjustments
          where commission_id='73000000-0000-0000-0000-000000000001')<>2
     or (select status from public.affiliate_commissions
          where id='73000000-0000-0000-0000-000000000001')<>'approved' then
    raise exception 'affiliate refund trigger must post two 100-paisa deltas and keep partial commission approved';
  end if;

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

  select count(*) into v_unbalanced
    from public.journal_entries je
    join public.journal_lines jl on jl.journal_entry_id=je.id
   where je.idempotency_key like 'refund%'
   group by je.id
  having sum(jl.debit_paisa)<>sum(jl.credit_paisa);

  if coalesce(v_unbalanced,0)<>0 then
    raise exception 'refund journal entries are unbalanced';
  end if;

  -- The two partial refunds total 4,000; Seller NET reversal is 400,
  -- so retained clearing absorbs the remaining 3,600 (not revenue).
  if (select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)
        from public.journal_lines jl
        join public.ledger_accounts la on la.id=jl.account_id
       where la.account_code='marketplace_retained_clearing')
       <> (select balance_paisa+5400 from pg_temp.refund_retained_baseline) then
    raise exception 'retained clearing balance mismatch: expected baseline plus 5,400 after 4,000 refund and 400 seller NET reversal; actual balance %',
      (select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)
         from public.journal_lines jl
         join public.ledger_accounts la on la.id=jl.account_id
        where la.account_code='marketplace_retained_clearing');
  end if;

  -- The seller had already withdrawn the full original 1,000 NET earning.
  -- The two partial refunds must leave a 400 debit balance (seller debt).
  if (select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)
        from public.journal_lines jl join public.ledger_accounts la on la.id=jl.account_id
       where la.account_code='seller_payable_00000000000000000000000000000005') <> -400 then
    raise exception 'expected seller payable debit balance -400 after prior withdrawal and refunds; actual balance %', (select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0) from public.journal_lines jl join public.ledger_accounts la on la.id=jl.account_id where la.account_code='seller_payable_00000000000000000000000000000005');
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

-- A later NET earning of 400 must offset the debit balance before any new payout.
do $$
declare v_seller_account uuid; v_cash uuid;
begin
  select id into v_seller_account from public.ledger_accounts
   where account_code='seller_payable_00000000000000000000000000000005';
  select id into v_cash from public.ledger_accounts where account_code='cash_clearing';
  perform public.post_journal_entry(
    'fixture-future-net-earning','fixture',null,'Future NET earning offsets refund debt',
    jsonb_build_array(
      jsonb_build_object('account_id',v_cash,'debit_paisa',400,'credit_paisa',0),
      jsonb_build_object('account_id',v_seller_account,'debit_paisa',0,'credit_paisa',400)
    )
  );
  if (select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0)
        from public.journal_lines jl where jl.account_id=v_seller_account) <> 0 then
    raise exception 'future NET earnings did not fully offset seller refund debt';
  end if;
end $$;

-- Seller debt must block withdrawals until future NET earnings offset it.
insert into public.seller_profiles(user_id,verification_status)
values('00000000-0000-0000-0000-000000000005','approved');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',true);
set role authenticated;
do $$
declare v_message text;
begin
  begin
    perform public.request_seller_payout(
      1::bigint,'bank_transfer','***1234','seller-debt-blocked-payout-001'
    );
    raise exception 'seller with refund debt unexpectedly requested payout';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message not like '%payout exceeds available net seller payable%' then
      raise exception 'unexpected debt payout rejection: %',v_message;
    end if;
  end;
end $$;
reset role;

-- After the 400 debt is offset, a further 300 NET earning becomes payable.
do $$
declare v_seller_account uuid; v_cash uuid;
begin
  select id into v_seller_account from public.ledger_accounts
   where account_code='seller_payable_00000000000000000000000000000005';
  select id into v_cash from public.ledger_accounts where account_code='cash_clearing';
  perform public.post_journal_entry(
    'fixture-future-net-earning-300','fixture',null,'Additional NET earning after refund debt offset',
    jsonb_build_array(
      jsonb_build_object('account_id',v_cash,'debit_paisa',300,'credit_paisa',0),
      jsonb_build_object('account_id',v_seller_account,'debit_paisa',0,'credit_paisa',300)
    )
  );
end $$;

set role authenticated;
do $$
declare v_first uuid; v_retry uuid; v_message text;
begin
  v_first := public.request_seller_payout(
    300::bigint,'bank_transfer','***1234','seller-debt-offset-payout-001'
  );
  v_retry := public.request_seller_payout(
    300,'bank_transfer','***1234','seller-debt-offset-payout-001'
  );
  if v_first is distinct from v_retry then
    raise exception 'same payout idempotency key did not return the original request';
  end if;

  begin
    perform public.request_seller_payout(
      1::bigint,'bank_transfer','***1234','seller-debt-offset-payout-002'
    );
    raise exception 'seller requested more than the post-debt available balance';
  exception when others then
    get stacked diagnostics v_message=message_text;
    if v_message not like '%payout exceeds available net seller payable%' then
      raise exception 'unexpected over-reservation rejection: %',v_message;
    end if;
  end;
end $;
reset role;

-- A payout request reserves the seller's remaining 300 paisa. A new refund
-- commission reversal of 100 paisa must not consume that pending reservation.
insert into public.refunds(
 id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by
) values(
 '40000000-0000-0000-0000-000000000006',
 '20000000-0000-0000-0000-000000000001',
 'refund-while-payout-pending',1000,'refund while payout is pending','requested',
 '00000000-0000-0000-0000-000000000001'
);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.admin_review_refund(
 '40000000-0000-0000-0000-000000000006','approved','Approve pending payout reservation regression'
);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $test$
declare v_message text;
begin
 begin
  perform public.admin_complete_refund(
   '40000000-0000-0000-0000-000000000006',
   'provider-ref-pending-payout','https://proof.example/refund-pending-payout',
   'Refund must preserve pending payout reservation'
  );
  raise exception 'TEST FAILED: refund consumed seller payable reserved by a pending payout';
 exception when others then
  get stacked diagnostics v_message=message_text;
  if v_message<>'seller payable balance is reserved for pending payouts' then
   raise exception 'TEST FAILED: unexpected pending-payout refund rejection: %',v_message;
  end if;
 end;
end
$test$;
reset role;

rollback;
select 'Staging refund delta + maker-checker integration test passed' as result;
