#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
request_id="60000000-0000-0000-0000-000000000004"
"${DB[@]}" -c "insert into public.seller_payout_requests(id,seller_id,amount_minor) values ('$request_id','10000000-0000-0000-0000-000000000001',5000)"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false); select public.admin_review_seller_payout('$request_id','approve',null,null)"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false); select pg_sleep(1); select public.admin_review_seller_payout('$request_id','mark_paid',null,'RACE-REF-B-0001')" >/tmp/payout-race-b.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',false); select pg_sleep(1); select public.admin_review_seller_payout('$request_id','mark_paid',null,'RACE-REF-C-0001')" >/tmp/payout-race-c.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
successes=$(( (s1 == 0) + (s2 == 0) ))
failures=$(( (s1 != 0) + (s2 != 0) ))
if [[ $successes -ne 1 || $failures -ne 1 ]]; then
 cat /tmp/payout-race-b.log /tmp/payout-race-c.log
 echo "Expected exactly one concurrent settlement to succeed and one to lose the row-lock race; got statuses $s1 and $s2" >&2
 exit 1
fi
failed_log=/tmp/payout-race-b.log
if [[ $s1 -eq 0 ]]; then failed_log=/tmp/payout-race-c.log; fi
if ! grep -Fq "Only approved payouts can be marked paid" "$failed_log"; then
 cat /tmp/payout-race-b.log /tmp/payout-race-c.log
 echo "Losing concurrent request failed for an unexpected reason" >&2
 exit 1
fi
status=$("${DB[@]}" -At -c "select status from public.seller_payout_requests where id='$request_id'")
journals=$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_id='$request_id'")
paid_events=$("${DB[@]}" -At -c "select count(*) from public.seller_payout_events where payout_request_id='$request_id' and new_status='paid'")
if [[ "$status" != "paid" || "$journals" != "1" || "$paid_events" != "1" ]]; then
 cat /tmp/payout-race-b.log /tmp/payout-race-c.log
 echo "Maker-checker race invariant failed: status=$status journals=$journals paid_events=$paid_events" >&2
 exit 1
fi
echo "Concurrent maker-checker baseline passed: exactly one settlement, one ledger journal, and one paid event."
