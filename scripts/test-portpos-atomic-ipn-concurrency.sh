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
psql "${DB_ARGS[@]}" -Atqc "do \\$\\$ declare n integer; a text; o text; begin select count(*) into n from public.payment_records where order_id='81000000-0000-0000-0000-000000000004'; select status into a from public.portpos_payment_attempts where id='83000000-0000-0000-0000-000000000004'; select status into o from public.orders where id='81000000-0000-0000-0000-000000000004'; if n<>1 or a<>'verified' or o<>'paid' then raise exception 'Concurrent IPN race left inconsistent state: %, %, %',n,a,o; end if; end \\$\\$;"
echo "Concurrent duplicate PortPos IPN race Release Gate passed."
