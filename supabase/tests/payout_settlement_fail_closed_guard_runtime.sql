\set ON_ERROR_STOP on
-- Run only against a disposable full-schema PostgreSQL database after applying
-- the draft guard. Never run against Live.
begin;

do $test$
declare
  v_request_id uuid;
  v_seller_id uuid;
  v_insert_blocked boolean := false;
  v_update_blocked boolean := false;
begin
  select id into v_seller_id
    from public.profiles
   where role='seller' and is_active=true
   limit 1;

  if v_seller_id is null then
    raise exception 'Test fixture missing: expected an active seller profile';
  end if;

  begin
    insert into public.seller_payout_requests(seller_id, amount_minor, currency, status)
    values (v_seller_id, 1, 'BDT', 'paid');
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_insert_blocked := true;
  end;

  if not v_insert_blocked then
    raise exception 'Fail-closed payout settlement guard did not block direct paid insert';
  end if;

  insert into public.seller_payout_requests(seller_id, amount_minor, currency, status)
  values (v_seller_id, 1, 'BDT', 'requested')
  returning id into v_request_id;

  begin
    update public.seller_payout_requests
       set status='paid'
     where id=v_request_id;
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_update_blocked := true;
  end;

  if not v_update_blocked then
    raise exception 'Fail-closed payout settlement guard did not block paid transition';
  end if;
end
$test$;


-- The guard is deliberately a release lock: even the authenticated,
-- maker/checker SECURITY DEFINER RPC must not settle while release is closed.
-- Seller B has a verified payable balance from the preceding full-schema
-- payment runtime; Admin A approved this request and Admin B attempts settlement.
insert into public.seller_payout_requests(
  id,seller_id,amount_minor,status,approved_by,approved_at,reviewed_by,reviewed_at
) values (
  '63000000-0000-0000-0000-000000000001',
  '11000000-0000-0000-0000-000000000002',
  1000,'approved',
  '22000000-0000-0000-0000-000000000001',now(),
  '22000000-0000-0000-0000-000000000001',now()
);

-- Seed a balanced disposable payable credit so the settlement RPC reaches the
-- status trigger regardless of preceding refund-runtime fixture balances.
insert into public.ledger_transactions(
  id,reference_type,reference_id,memo,created_by
) values (
  '64000000-0000-0000-0000-000000000001',
  'test_seed',null,'Seed for fail-closed settlement RPC regression',
  '22000000-0000-0000-0000-000000000001'
);
insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
select '64000000-0000-0000-0000-000000000001'::uuid,id,1000000,0
  from public.ledger_accounts where code='1000' and account_type='asset' and currency='BDT' and is_active
union all
select '64000000-0000-0000-0000-000000000001'::uuid,id,0,1000000
  from public.ledger_accounts
 where seller_id='11000000-0000-0000-0000-000000000002'
   and account_type='liability' and currency='BDT' and is_active;

do $seed_balance$
begin
  if not public.ledger_transaction_is_balanced('64000000-0000-0000-0000-000000000001') then
    raise exception 'Fail-closed RPC regression seed journal is not balanced';
  end if;
end
$seed_balance$;


set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);

do $rpc_guard$
declare v_rpc_blocked boolean := false;
begin
  begin
    perform public.admin_review_seller_payout(
      '63000000-0000-0000-0000-000000000001',
      'mark_paid',null,'FAIL-CLOSED-RPC-TEST-01'
    );
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_rpc_blocked := true;
  end;

  if not v_rpc_blocked then
    raise exception 'Fail-closed payout guard did not block SECURITY DEFINER settlement RPC';
  end if;
end
$rpc_guard$;
reset role;

rollback;
select 'Payout settlement fail-closed direct and SECURITY DEFINER RPC regressions passed' as result;
