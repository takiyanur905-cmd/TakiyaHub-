\set ON_ERROR_STOP on
-- Disposable PostgreSQL integration test only.
-- Prerequisites:
--   1) migrations 001-010 (including payout maker-checker draft) applied
--   2) supabase/drafts/20261221_refund_schema.sql applied
--   3) refund request/admin + processing/completion RPC drafts applied
--   4) supabase/tests/full_schema_payment_earning_runtime.sql already ran in
--      the same disposable database and committed its fixtures.
--
-- Proves: a refund after a seller has withdrawn creates a negative Seller
-- Payable balance; future verified earnings first offset that debt; payouts
-- remain blocked until the payable balance becomes positive.

begin;

-- Baseline from full_schema_payment_earning_runtime.sql:
-- Seller A had 9,500 minor units earned, then paid out 5,000, leaving 4,500.
do $$
declare v_balance bigint;
begin
  select coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint into v_balance
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where a.seller_id='11000000-0000-0000-0000-000000000001'
     and a.account_type='liability' and a.currency='BDT' and a.is_active;
  if v_balance<>4500 then
    raise exception 'fixture mismatch: expected Seller A payable 4500 before refund, got %',v_balance;
  end if;
end $$;

-- Create an approved full-line refund for Seller A's 10,001-minor-unit item.
insert into public.refund_requests(
  id,order_id,payment_record_id,customer_id,currency,amount_minor,status,
  reason,customer_idempotency_key,reviewed_by,reviewed_at
)
select
 '81000000-0000-0000-0000-000000000001',
 o.id,pr.id,o.customer_id,'BDT',10001,'approved',
 'Full refund after seller payout','debt-recovery-refund-01',
 '22000000-0000-0000-0000-000000000001',now()
from public.orders o
join public.payment_records pr on pr.order_id=o.id
where o.id='71000000-0000-0000-0000-000000000001'
  and pr.status='verified';

insert into public.refund_request_lines(
 refund_request_id,order_item_id,seller_id,gross_refund_minor
)
values(
 '81000000-0000-0000-0000-000000000001',
 (select id from public.order_items
   where order_id='71000000-0000-0000-0000-000000000001'
     and seller_id='11000000-0000-0000-0000-000000000001'),
 '11000000-0000-0000-0000-000000000001',10001
);

insert into public.refund_events(
 refund_request_id,actor_id,event_type,from_status,to_status,note
) values(
 '81000000-0000-0000-0000-000000000001',
 '22000000-0000-0000-0000-000000000001',
 'approved','requested','approved','Approved in isolated debt-recovery fixture'
);

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_mark_refund_processing(
 '81000000-0000-0000-0000-000000000001','Provider settlement initiated in isolated fixture'
);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_complete_refund_request(
 '81000000-0000-0000-0000-000000000001',
 'DEBT-RECOVERY-REFUND-001',
 'Isolated provider refund confirmation'
);
reset role;

-- Refund debits Seller NET 9,500. The seller had only 4,500 left after
-- withdrawing 5,000, so the correct balance is now -5,000.
do $$
declare v_balance bigint; v_refund_net bigint;
begin
  select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where a.seller_id='11000000-0000-0000-0000-000000000001'
     and a.account_type='liability' and a.currency='BDT' and a.is_active;
  select sum(seller_net_refund_minor)::bigint into v_refund_net
    from public.refund_request_lines
   where refund_request_id='81000000-0000-0000-0000-000000000001';
  if v_refund_net<>9500 then
    raise exception 'expected seller net refund 9500, got %',v_refund_net;
  end if;
  if v_balance<>-5000 then
    raise exception 'refund after withdrawal should create -5000 payable debt, got %',v_balance;
  end if;
end $$;

-- A negative payable must not permit a payout request.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $$
begin
  begin
    perform public.request_seller_payout(1,'must be blocked while Seller Payable is negative');
    raise exception 'payout was incorrectly allowed against negative Seller Payable';
  exception when others then
    if sqlerrm='payout was incorrectly allowed against negative Seller Payable' then raise; end if;
    if sqlerrm not like '%exceeds available accrued payable%' then raise; end if;
  end;
end $$;
reset role;

-- First future earning: 4,750 NET offsets the 5,000 debt, leaving -250.
set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000002',
 'test-provider','PAYMENT-DEBT-RECOVERY-002',5000,250,'BDT'
);
reset role;

do $$
declare v_balance bigint;
begin
  select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where a.seller_id='11000000-0000-0000-0000-000000000001'
     and a.account_type='liability' and a.currency='BDT' and a.is_active;
  if v_balance<>-250 then
    raise exception 'first future earning should leave -250 debt, got %',v_balance;
  end if;
end $$;

-- Second future earning adds another 4,750 NET; only 4,500 becomes withdrawable.
insert into public.orders(
 id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor
) values(
 '71000000-0000-0000-0000-000000000003',
 '21000000-0000-0000-0000-000000000001',
 'pending_payment','BDT',5000,0,5000
);

insert into public.order_items(
 order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor
) values(
 '71000000-0000-0000-0000-000000000003',
 '72000000-0000-0000-0000-000000000003',
 '11000000-0000-0000-0000-000000000001',
 'Debt recovery future sale',5000,1,5000
);

set role service_role;
select set_config('request.jwt.claim.role','service_role',false);
select public.record_verified_order_payment(
 '71000000-0000-0000-0000-000000000003',
 'test-provider','PAYMENT-DEBT-RECOVERY-003',5000,250,'BDT'
);
reset role;

do $$
declare v_balance bigint;
begin
  select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where a.seller_id='11000000-0000-0000-0000-000000000001'
     and a.account_type='liability' and a.currency='BDT' and a.is_active;
  if v_balance<>4500 then
    raise exception 'future earnings should first clear debt and leave 4500 available, got %',v_balance;
  end if;
end $$;

-- Seller may request only the remaining positive balance, not 4,501.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $$
begin
  begin
    perform public.request_seller_payout(4501,'one minor unit above debt-adjusted payable');
    raise exception 'payout above debt-adjusted payable unexpectedly succeeded';
  exception when others then
    if sqlerrm='payout above debt-adjusted payable unexpectedly succeeded' then raise; end if;
    if sqlerrm not like '%exceeds available accrued payable%' then raise; end if;
  end;
end $$;

create temporary table debt_recovery_payout(payout_id uuid);
grant select,insert on debt_recovery_payout to authenticated;
insert into debt_recovery_payout
select public.request_seller_payout(4500,'exact remaining payable after refund debt recovery');
reset role;

-- Two-person payout maker-checker remains enforced after the debt recovery.
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false);
select public.admin_review_seller_payout(
 (select payout_id from debt_recovery_payout),'approve',null,null
);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false);
select public.admin_review_seller_payout(
 (select payout_id from debt_recovery_payout),'mark_paid',null,'DEBT-RECOVERY-PAYOUT-001'
);
reset role;

do $$
declare v_balance bigint; v_tx uuid;
begin
  select coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint into v_balance
    from public.ledger_entries e
    join public.ledger_accounts a on a.id=e.account_id
   where a.seller_id='11000000-0000-0000-0000-000000000001'
     and a.account_type='liability' and a.currency='BDT' and a.is_active;
  if v_balance<>0 then
    raise exception 'seller payable should be zero after exact debt recovery payout, got %',v_balance;
  end if;
  select id into v_tx from public.ledger_transactions
   where reference_type='seller_payout'
     and reference_id=(select payout_id from debt_recovery_payout);
  if v_tx is null or not public.ledger_transaction_is_balanced(v_tx) then
    raise exception 'debt recovery payout journal missing or unbalanced';
  end if;
  if (select status from public.seller_payout_requests
       where id=(select payout_id from debt_recovery_payout))<>'paid' then
    raise exception 'debt recovery payout did not reach paid status';
  end if;
end $$;

rollback;
select 'refund-after-withdrawal and future-earning debt-recovery runtime checks passed' as result;
