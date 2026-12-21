#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

# Two approved refunds each claim 6,000 of the same 10,000-paisa payment.
# Payment-row locking must allow only one completion; the other must observe
# the committed first refund and reject the cumulative over-refund.
"${DB[@]}" -c "insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000000005')
 on conflict do nothing"
"${DB[@]}" -c "insert into public.orders(id,customer_id,seller_id)
 values ('51000000-0000-0000-0000-000000000001',
         '00000000-0000-0000-0000-000000000005',null)"
"${DB[@]}" -c "insert into public.payments(id,order_id,amount_paisa)
 values ('52000000-0000-0000-0000-000000000001',
         '51000000-0000-0000-0000-000000000001',10000)"
"${DB[@]}" -c "insert into public.journal_entries(idempotency_key,source_type,source_id,description)
 values ('customer-payment:52000000-0000-0000-0000-000000000001','customer_payment',
         '52000000-0000-0000-0000-000000000001','Race fixture original captured payment')"
"${DB[@]}" -c "insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
 select je.id,la.id,x.debit,x.credit
 from (values
   ('cash_clearing',10000::bigint,0::bigint),
   ('marketplace_retained_clearing',0::bigint,10000::bigint)
 ) x(account_code,debit,credit)
 join public.journal_entries je
   on je.idempotency_key='customer-payment:52000000-0000-0000-0000-000000000001'
 join public.ledger_accounts la on la.account_code=x.account_code"
"${DB[@]}" -c "insert into public.refunds(id,payment_id,idempotency_key,amount_paisa,reason,status,requested_by)
 values
 ('53000000-0000-0000-0000-000000000001','52000000-0000-0000-0000-000000000001','refund-race-a',6000,'concurrent refund A','requested','00000000-0000-0000-0000-000000000005'),
 ('53000000-0000-0000-0000-000000000002','52000000-0000-0000-0000-000000000001','refund-race-b',6000,'concurrent refund B','requested','00000000-0000-0000-0000-000000000005')"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false); select public.admin_review_refund('53000000-0000-0000-0000-000000000001','approved','race approval A'); select public.admin_review_refund('53000000-0000-0000-0000-000000000002','approved','race approval B')"

"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false); select pg_sleep(0.2); select public.admin_complete_refund('53000000-0000-0000-0000-000000000001','provider-race-a','https://proof.example/refund-race-a','concurrent provider confirmation A')" >/tmp/refund-race-a.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false); select pg_sleep(0.2); select public.admin_complete_refund('53000000-0000-0000-0000-000000000002','provider-race-b','https://proof.example/refund-race-b','concurrent provider confirmation B')" >/tmp/refund-race-b.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -eq 0 && $s2 -eq 0 ]] || [[ $s1 -ne 0 && $s2 -ne 0 ]]; then
  cat /tmp/refund-race-a.log /tmp/refund-race-b.log
  echo "Expected exactly one concurrent refund completion to succeed; got $s1 and $s2" >&2
  exit 1
fi

completed="$( "${DB[@]}" -At -c "select count(*) from public.refunds where payment_id='52000000-0000-0000-0000-000000000001' and status='completed'")"
journals="$( "${DB[@]}" -At -c "select count(*) from public.journal_entries where idempotency_key in ('refund:53000000-0000-0000-0000-000000000001','refund:53000000-0000-0000-0000-000000000002')")"
total="$( "${DB[@]}" -At -c "select coalesce(sum(amount_paisa),0) from public.refunds where payment_id='52000000-0000-0000-0000-000000000001' and status='completed'")"
if [[ "$completed" != "1" || "$journals" != "1" || "$total" != "6000" ]]; then
  cat /tmp/refund-race-a.log /tmp/refund-race-b.log
  echo "Refund race invariant failed: completed=$completed journals=$journals total=$total" >&2
  exit 1
fi
echo "Staging concurrent refund completion race passed: one completion, one journal, no over-refund."
