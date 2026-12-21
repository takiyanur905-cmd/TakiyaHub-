#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

"\${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false); select pg_sleep(0.4); select public.admin_complete_refund_request('78000000-0000-0000-0000-000000000001','CONCURRENT-REFUND-A-001','Concurrent refund A provider proof')" >/tmp/refund-race-a.log 2>&1 &
p1=$!
"\${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select pg_sleep(0.4); select public.admin_complete_refund_request('78000000-0000-0000-0000-000000000002','CONCURRENT-REFUND-B-001','Concurrent refund B provider proof')" >/tmp/refund-race-b.log 2>&1 &
p2=$!

set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -eq 0 && $s2 -eq 0 ]] || [[ $s1 -ne 0 && $s2 -ne 0 ]]; then
 cat /tmp/refund-race-a.log /tmp/refund-race-b.log
 echo "Expected exactly one concurrent refund completion to succeed; got statuses $s1 and $s2" >&2
 exit 1
fi

completed=$("\${DB[@]}" -At -c "select count(*) from public.refund_requests where id in ('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000002') and status='completed'")
processing=$("\${DB[@]}" -At -c "select count(*) from public.refund_requests where id in ('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000002') and status='processing'")
journals=$("\${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_type='customer_refund' and reference_id in ('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000002')")
refunded=$("\${DB[@]}" -At -c "select coalesce(sum(amount_minor),0) from public.refund_requests where id in ('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000002') and status='completed'")
payment_status=$("\${DB[@]}" -At -c "select status from public.payment_records where order_id='77000000-0000-0000-0000-000000000001'")

if [[ "$completed" != "1" || "$processing" != "1" || "$journals" != "1" || "$refunded" != "6000" || "$payment_status" != "partially_refunded" ]]; then
 cat /tmp/refund-race-a.log /tmp/refund-race-b.log
 echo "Refund race invariant failed: completed=$completed processing=$processing journals=$journals refunded=$refunded payment_status=$payment_status" >&2
 exit 1
fi
echo "Concurrent refund completion race passed: one completion, one remaining processing, one journal, cumulative refund capped at 6000."
