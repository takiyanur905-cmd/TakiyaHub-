#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
order="7f2a8c9d-4e6b-4d1a-9f03-8c6e5b4a2d10"
payment="$("${DB[@]}" -At -c "select id from public.payment_records where order_id='$order' and status in ('verified','partially_refunded') order by created_at desc limit 1")"
customer="21000000-0000-0000-0000-000000000001"
item="$("${DB[@]}" -At -c "select id from public.order_items where order_id='$order' order by id limit 1")"
if [[ -z "$payment" || -z "$item" ]]; then echo "Refund concurrency fixture payment or item is missing" >&2; exit 1; fi

# The preceding runtime test completes 4,000 of this 10,001 line. Two sessions
# each request 4,000; payment/order/item locks must serialize the reservations.
request_sql() {
  local reason="$1"
  "${DB[@]}" -c "begin;
    set role authenticated;
    select set_config('request.jwt.claim.role','authenticated',false);
    select set_config('request.jwt.claim.sub','$customer',false);
    select pg_sleep(0.15);
    select public.request_order_refund_items(
      '$payment'::uuid,
      jsonb_build_array(jsonb_build_object('order_item_id','$item'::uuid,'amount_minor',4000)),
      '$reason'
    );
    commit;"
}
set +e
request_sql "concurrent partial refund A" >/tmp/refund-item-race-a.log 2>&1 & p1=$!
request_sql "concurrent partial refund B" >/tmp/refund-item-race-b.log 2>&1 & p2=$!
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $(( (s1 == 0) + (s2 == 0) )) -ne 1 ]]; then
  cat /tmp/refund-item-race-a.log /tmp/refund-item-race-b.log
  echo "Expected exactly one concurrent item refund request to succeed; got $s1 and $s2" >&2
  exit 1
fi
requests="$("${DB[@]}" -At -c "select count(*) from public.refund_requests where customer_reason in ('concurrent partial refund A','concurrent partial refund B')")"
reserved="$("${DB[@]}" -At -c "select coalesce(sum(rri.amount_minor),0) from public.refund_request_items rri join public.refund_requests rr on rr.id=rri.refund_request_id where rri.order_item_id='$item' and rr.status in ('requested','approved','completed')")"
if [[ "$requests" != "1" || "$reserved" != "8000" ]]; then
  cat /tmp/refund-item-race-a.log /tmp/refund-item-race-b.log
  echo "Item refund race invariant failed: requests=$requests reserved=$reserved" >&2
  exit 1
fi
echo "Concurrent item-level partial refund race passed: exactly one request reserved; line total not exceeded."
