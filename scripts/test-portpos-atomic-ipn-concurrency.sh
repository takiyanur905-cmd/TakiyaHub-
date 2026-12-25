#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB_ARGS=(-h 127.0.0.1 -U postgres -d atomic_ipn -v ON_ERROR_STOP=1)
CALL="select set_config('request.jwt.claims','{\"role\":\"service_role\"}',false); select public.record_verified_portpos_payment('83000000-0000-0000-0000-000000000004','portpos-invoice-atomic-race','TH-ATOMIC-RACE',4800);"
psql "${DB_ARGS[@]}" -Atqc "$CALL" > /tmp/portpos-ipn-race-a.txt &
pid_a=$!
psql "${DB_ARGS[@]}" -Atqc "$CALL" > /tmp/portpos-ipn-race-b.txt &
pid_b=$!
wait "$pid_a"
wait "$pid_b"
id_a="$(tail -n 1 /tmp/portpos-ipn-race-a.txt)"
id_b="$(tail -n 1 /tmp/portpos-ipn-race-b.txt)"
if [[ -z "$id_a" || "$id_a" != "$id_b" ]]; then
  echo "Concurrent duplicate IPNs did not return the same payment ID"
  cat /tmp/portpos-ipn-race-a.txt /tmp/portpos-ipn-race-b.txt
  exit 1
fi
state="$(psql "${DB_ARGS[@]}" -Atqc "select (select count(*) from public.payment_records where order_id='81000000-0000-0000-0000-000000000004')||':'||(select status from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000004')||':'||(select status from public.orders where id='81000000-0000-0000-0000-000000000004')")"
if [[ "$state" != "1:verified:paid" ]]; then echo "Concurrent IPN race left inconsistent state: $state"; exit 1; fi
echo "Concurrent duplicate PortPos IPN race Release Gate passed."
