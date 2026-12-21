#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
psql_cmd=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

"${psql_cmd[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false); select pg_sleep(0.35); select public.customer_cancel_refund_request('78000000-0000-0000-0000-000000000003','Customer requested cancellation before provider settlement')" >/tmp/refund-cancel-race.log 2>&1 &
cancel_pid=$!
"${psql_cmd[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false); select pg_sleep(0.35); select public.admin_mark_refund_processing('78000000-0000-0000-0000-000000000003','Provider processing race contender')" >/tmp/refund-processing-race.log 2>&1 &
processing_pid=$!

set +e
wait "$cancel_pid"; cancel_status=$?
wait "$processing_pid"; processing_status=$?
set -e

if [[ ( "$cancel_status" -eq 0 && "$processing_status" -eq 0 ) || ( "$cancel_status" -ne 0 && "$processing_status" -ne 0 ) ]]; then
  cat /tmp/refund-cancel-race.log /tmp/refund-processing-race.log
  echo "Expected exactly one legal transition to win the cancellation/processing race." >&2
  exit 1
fi

final_status=$("${psql_cmd[@]}" -At -c "select status from public.refund_requests where id='78000000-0000-0000-0000-000000000003'")
transition_events=$("${psql_cmd[@]}" -At -c "select count(*) from public.refund_events where refund_request_id='78000000-0000-0000-0000-000000000003' and event_type in ('cancelled','processing') and from_status='approved'")
if [[ "$final_status" != "cancelled" && "$final_status" != "processing" ]]; then
  echo "Unexpected terminal state after race: $final_status" >&2
  exit 1
fi
if [[ "$transition_events" != "1" ]]; then
  echo "Expected exactly one approved->cancelled/processing event, got $transition_events" >&2
  exit 1
fi
echo "Refund cancellation-vs-processing race passed: one legal transition and one audit event."
