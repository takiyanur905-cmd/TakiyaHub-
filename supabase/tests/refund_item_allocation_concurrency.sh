#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:?PGHOST is required}"
: "${PGUSER:?PGUSER is required}"
: "${PGDATABASE:?PGDATABASE is required}"
: "${PGPASSWORD:?PGPASSWORD is required}"

psql_base=(psql -X -qAt -h "$PGHOST" -U "$PGUSER" -d "$PGDATABASE" -v ON_ERROR_STOP=1)
order_id="71000000-0000-0000-0000-000000000001"
payment_id="$("${psql_base[@]}" -c "select id from public.payment_records where order_id='$order_id'")"
item_id="$("${psql_base[@]}" -c "select id from public.order_items where order_id='$order_id' and product_title_snapshot='Seller A item'")"

if [[ -z "$payment_id" || -z "$item_id" ]]; then
  echo "Concurrency fixture payment/item is missing" >&2
  exit 1
fi

run_request() {
  local label="$1"
  "${psql_base[@]}" -c "
    begin;
    select set_config('request.jwt.claim.role','authenticated',true);
    select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',true);
    -- Synchronize both sessions so they contend for the same payment/order/item locks.
    select pg_sleep(1);
    select public.request_order_refund_items(
      '$payment_id',
      jsonb_build_array(jsonb_build_object(
        'order_item_id','$item_id',
        'amount_minor',2000
      )),
      'Concurrent item refund reservation $label'
    );
    commit;
  "
}

run_request A >/tmp/refund-concurrency-a.log 2>&1 &
pid_a=$!
run_request B >/tmp/refund-concurrency-b.log 2>&1 &
pid_b=$!

if wait "$pid_a"; then result_a=0; else result_a=$?; fi
if wait "$pid_b"; then result_b=0; else result_b=$?; fi

successes=$(( (result_a == 0) + (result_b == 0) ))
if [[ "$successes" -ne 1 ]]; then
  cat /tmp/refund-concurrency-a.log /tmp/refund-concurrency-b.log
  echo "Expected exactly one concurrent reservation to succeed; got $successes" >&2
  exit 1
fi

reserved="$("${psql_base[@]}" -c "
  select coalesce(sum(rri.amount_minor),0)
  from public.refund_request_items rri
  join public.refund_requests rr on rr.id=rri.refund_request_id
  where rri.order_item_id='$item_id'
    and rr.status in ('requested','approved','completed')
")"
if [[ "$reserved" -gt 10001 ]]; then
  echo "Concurrent requests over-reserved the item line: $reserved" >&2
  exit 1
fi

echo "Concurrent item refund reservation passed: exactly one request committed; reserved=$reserved"
