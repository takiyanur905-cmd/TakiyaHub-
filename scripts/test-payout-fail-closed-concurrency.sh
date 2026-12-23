#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
request_id="60000000-0000-0000-0000-000000000004"
"${DB[@]}" -c "insert into public.seller_payout_requests(id,seller_id,amount_minor) values ('$request_id','10000000-0000-0000-0000-000000000001',5000)"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false); select public.admin_review_seller_payout('$request_id','approve',null,null)"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false); select pg_sleep(1); select public.admin_review_seller_payout('$request_id','mark_paid',null,'RACE-REF-B-0001')" >/tmp/payout-fail-closed-b.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',false); select pg_sleep(1); select public.admin_review_seller_payout('$request_id','mark_paid',null,'RACE-REF-C-0001')" >/tmp/payout-fail-closed-c.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -eq 0 || $s2 -eq 0 ]]; then
 cat /tmp/payout-fail-closed-b.log /tmp/payout-fail-closed-c.log
 echo "Fail-closed payout gate allowed a concurrent settlement attempt; statuses $s1 and $s2" >&2
 exit 1
fi
for log in /tmp/payout-fail-closed-b.log /tmp/payout-fail-closed-c.log; do
 if ! grep -Fq "Payout settlement is disabled pending the independent Release Gate" "$log"; then
  cat /tmp/payout-fail-closed-b.log /tmp/payout-fail-closed-c.log
  echo "Concurrent payout request failed for an unexpected reason: $log" >&2
  exit 1
 fi
done
status=$("${DB[@]}" -At -c "select status from public.seller_payout_requests where id='$request_id'")
journals=$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_id='$request_id'")
if [[ "$status" != "approved" || "$journals" != "0" ]]; then
 cat /tmp/payout-fail-closed-b.log /tmp/payout-fail-closed-c.log
 echo "Fail-closed race invariant failed: status=$status journals=$journals" >&2
 exit 1
fi
echo "Concurrent payout settlement attempts correctly fail closed: request remains approved and no ledger journal is created."
