#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select pg_sleep(0.35); select public.admin_complete_refund_request('78000000-0000-0000-0000-000000000004','DUPLICATE-REFUND-REF-001','Concurrent provider reference contender A')" >/tmp/ref-provider-a.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select pg_sleep(0.35); select public.admin_complete_refund_request('78000000-0000-0000-0000-000000000005','DUPLICATE-REFUND-REF-001','Concurrent provider reference contender B')" >/tmp/ref-provider-b.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ ( "$s1" -eq 0 && "$s2" -eq 0 ) || ( "$s1" -ne 0 && "$s2" -ne 0 ) ]]; then
 cat /tmp/ref-provider-a.log /tmp/ref-provider-b.log
 echo "Expected exactly one refund to claim the duplicate provider reference." >&2
 exit 1
fi
completed=$("${DB[@]}" -At -c "select count(*) from public.refund_requests where id in ('78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000005') and status='completed'")
journals=$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_type='customer_refund' and reference_id in ('78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000005')")
ref_count=$("${DB[@]}" -At -c "select count(*) from public.refund_requests where lower(trim(provider_refund_reference))='duplicate-refund-ref-001'")
if [[ "$completed" != "1" || "$journals" != "1" || "$ref_count" != "1" ]]; then
 echo "Duplicate provider reference invariant failed: completed=$completed journals=$journals refs=$ref_count" >&2
 exit 1
fi
echo "Duplicate provider-reference race passed: one completion, one journal, one normalized reference."
