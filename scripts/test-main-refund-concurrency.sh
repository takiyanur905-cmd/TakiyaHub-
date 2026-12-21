#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD="${PGPASSWORD:-postgres}"
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

refund_a="$("${DB[@]}" -At -c "select id from public.refund_requests where order_id='71000000-0000-0000-0000-000000000004' and amount_minor=3333 and status='approved'")"
refund_b="$("${DB[@]}" -At -c "select id from public.refund_requests where order_id='71000000-0000-0000-0000-000000000004' and amount_minor=6667 and status='approved'")"
if [[ -z "$refund_a" || -z "$refund_b" ]]; then
  echo "Expected two approved Main-schema refund race fixtures." >&2
  exit 1
fi

"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select pg_sleep(0.2); select public.admin_complete_order_refund('$refund_a','REFUND-RACE-PROVIDER-A','evidence:refund-race-a','concurrent provider confirmation A')" >/tmp/main-refund-race-a.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select pg_sleep(0.2); select public.admin_complete_order_refund('$refund_b','REFUND-RACE-PROVIDER-B','evidence:refund-race-b','concurrent provider confirmation B')" >/tmp/main-refund-race-b.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -ne 0 || $s2 -ne 0 ]]; then
  cat /tmp/main-refund-race-a.log /tmp/main-refund-race-b.log
  echo "Both non-overlapping concurrent refund completions should succeed; got $s1 and $s2" >&2
  exit 1
fi

completed="$("${DB[@]}" -At -c "select count(*) from public.refund_requests where order_id='71000000-0000-0000-0000-000000000004' and status='completed'")"
total="$("${DB[@]}" -At -c "select coalesce(sum(amount_minor),0) from public.refund_requests where order_id='71000000-0000-0000-0000-000000000004' and status='completed'")"
adjustments="$("${DB[@]}" -At -c "select coalesce(sum(a.amount_minor),0) from public.refund_seller_adjustments a join public.refund_requests r on r.id=a.refund_request_id where r.order_id='71000000-0000-0000-0000-000000000004'")"
journals="$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_type='order_refund' and reference_id in ('$refund_a','$refund_b')")"
unbalanced="$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions t where t.reference_type='order_refund' and t.reference_id in ('$refund_a','$refund_b') and not public.ledger_transaction_is_balanced(t.id)")"
seller_a="$("${DB[@]}" -At -c "select coalesce(sum(a.amount_minor),0) from public.refund_seller_adjustments a join public.refund_requests r on r.id=a.refund_request_id where r.order_id='71000000-0000-0000-0000-000000000004' and a.seller_id='11000000-0000-0000-0000-000000000001'")"
seller_b="$("${DB[@]}" -At -c "select coalesce(sum(a.amount_minor),0) from public.refund_seller_adjustments a join public.refund_requests r on r.id=a.refund_request_id where r.order_id='71000000-0000-0000-0000-000000000004' and a.seller_id='11000000-0000-0000-0000-000000000002'")"
status="$("${DB[@]}" -At -c "select status from public.payment_records where order_id='71000000-0000-0000-0000-000000000004'")"
if [[ "$completed" != "2" || "$total" != "10000" || "$adjustments" != "10000" || "$journals" != "2" || "$unbalanced" != "0" || "$seller_a" != "5000" || "$seller_b" != "5000" || "$status" != "refunded" ]]; then
  echo "Main refund race invariant failed: completed=$completed total=$total adjustments=$adjustments journals=$journals unbalanced=$unbalanced seller_a=$seller_a seller_b=$seller_b payment_status=$status" >&2
  exit 1
fi
echo "Main-schema concurrent refund completion passed: two serialized completions, exact cumulative Seller NET, balanced journals, no over-refund."
