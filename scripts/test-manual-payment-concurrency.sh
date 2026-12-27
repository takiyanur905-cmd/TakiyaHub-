#!/usr/bin/env bash
set -euo pipefail

PGHOST="${PGHOST:-127.0.0.1}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGDATABASE="${PGDATABASE:-postgres}"
export PGHOST PGPORT PGUSER PGDATABASE

approve() {
  psql -X -qAt -v ON_ERROR_STOP=1 -c "
    select set_config('request.jwt.claim.role','service_role',false);
    select public.finalize_manual_payment_review(
      (select id from public.manual_payment_submissions where transaction_id_normalized='TX-CONCURRENT'),
      'approve','verified official wallet statement - concurrent test',true,12000,
      '91000000-0000-0000-0000-000000000003'
    );
  " | tail -n 1
}

tmp_a="$(mktemp)"
tmp_b="$(mktemp)"
trap 'rm -f "$tmp_a" "$tmp_b"' EXIT

approve >"$tmp_a" &
pid_a=$!
approve >"$tmp_b" &
pid_b=$!
wait "$pid_a"
wait "$pid_b"

payment_a="$(cat "$tmp_a")"
payment_b="$(cat "$tmp_b")"
if [[ -z "$payment_a" || "$payment_a" != "$payment_b" ]]; then
  echo "Concurrent Admin approvals did not return the same payment ID."
  exit 1
fi

payment_count="$(psql -X -qAt -v ON_ERROR_STOP=1 -c "
  select count(*) from public.payment_records
   where provider='manual_bkash' and provider_reference='TX-CONCURRENT';
")"
order_status="$(psql -X -qAt -v ON_ERROR_STOP=1 -c "
  select status from public.orders where id='92000000-0000-0000-0000-000000000004';
")"
approved_audits="$(psql -X -qAt -v ON_ERROR_STOP=1 -c "
  select count(*) from public.manual_payment_audit_events
   where submission_id=(select id from public.manual_payment_submissions where transaction_id_normalized='TX-CONCURRENT')
     and event_type='approved';
")"

[[ "$payment_count" == "1" ]]
[[ "$order_status" == "paid" ]]
[[ "$approved_audits" == "1" ]]

echo "Manual Payment concurrent approval gate passed: one payment, one audit, paid order."
