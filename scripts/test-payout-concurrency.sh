#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
"\${DB[@]}" -c "insert into public.seller_payout_requests(id,seller_id,amount_minor) values ('60000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001',5000)"
"\${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false); select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000003','approve',null,null)"
"\${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false); select pg_sleep(1); select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000003','mark_paid',null,'RACE-REF-B-0001')" >/tmp/payout-race-b.log 2>&1 &
p1=$!
"\${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',false); select pg_sleep(1); select public.admin_review_seller_payout('60000000-0000-0000-0000-000000000003','mark_paid',null,'RACE-REF-C-0001')" >/tmp/payout-race-c.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -eq 0 && $s2 -eq 0 ]] || [[ $s1 -ne 0 && $s2 -ne 0 ]]; then
 cat /tmp/payout-race-b.log /tmp/payout-race-c.log
 echo "Expected exactly one concurrent settlement to succeed; got statuses $s1 and $s2" >&2
 exit 1
fi
status=$("\${DB[@]}" -At -c "select status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000003'")
journals=$("\${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_id='60000000-0000-0000-0000-000000000003'")
events=$("\${DB[@]}" -At -c "select count(*) from public.seller_payout_events where payout_request_id='60000000-0000-0000-0000-000000000003'")
if [[ "$status" != "paid" || "$journals" != "1" || "$events" != "3" ]]; then
 cat /tmp/payout-race-b.log /tmp/payout-race-c.log
 echo "Race invariant failed: status=$status journals=$journals events=$events" >&2
 exit 1
fi
echo "Concurrent payout settlement race passed: exactly one payer, one journal, one paid transition."
