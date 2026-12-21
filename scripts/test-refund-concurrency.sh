#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
ORDER_ID="71000000-0000-0000-0000-000000000002"

# Create a separate paid order in the disposable full-schema fixture.
"${DB[@]}" -c "set role service_role; select set_config('request.jwt.claim.role','service_role',false); select public.record_verified_order_payment('${ORDER_ID}','test-provider','PAYMENT-REFUND-RACE-0001',5000,5000,'BDT')"

# Refund requests are product-scoped: resolve the fixture's order item and pass
# both order and item IDs to the current four-argument RPC.
item_id="$("${DB[@]}" -At -c "select id from public.order_items where order_id='${ORDER_ID}' and line_total_minor>=5000 order by id limit 1")"
if [[ -z "$item_id" ]]; then echo "No order item with at least 5000 minor units exists in refund race fixture" >&2; exit 1; fi

# Keep JWT setup out of stdout: refund_id must contain only the UUID returned
# by request_order_refund, not the set_config diagnostic rows.
refund_id="$(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q -A -t <<SQL
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false) as role_claim \gset
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false) as user_claim \gset
select public.request_order_refund('${ORDER_ID}'::uuid,'${item_id}'::uuid,5000::bigint,'Concurrent refund settlement race test');
SQL
)"
if [[ ! "$refund_id" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]]; then echo "Refund RPC did not return exactly one UUID (got: $refund_id)" >&2; exit 1; fi
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false); select public.admin_review_order_refund('${refund_id}','approve',null)"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select public.confirm_order_refund_settlement('${refund_id}')"

# Two trusted backend settlement workers race with separate finance actor evidence.
"${DB[@]}" -c "set role service_role; select set_config('request.jwt.claim.role','service_role',false); select pg_sleep(0.5); select public.record_verified_order_refund('${refund_id}','test-provider','REFUND-RACE-B-0001','22000000-0000-0000-0000-000000000002')" >/tmp/refund-race-b.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role service_role; select set_config('request.jwt.claim.role','service_role',false); select pg_sleep(0.5); select public.record_verified_order_refund('${refund_id}','test-provider','REFUND-RACE-C-0001','20000000-0000-0000-0000-000000000002')" >/tmp/refund-race-c.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -eq 0 && $s2 -eq 0 ]] || [[ $s1 -ne 0 && $s2 -ne 0 ]]; then
  cat /tmp/refund-race-b.log /tmp/refund-race-c.log
  echo "Expected exactly one concurrent refund settlement to succeed; got $s1 and $s2" >&2
  exit 1
fi
status="$("${DB[@]}" -At -c "select status from public.refund_requests where id='${refund_id}'")"
journals="$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_type='order_refund' and reference_id='${refund_id}'")"
events="$("${DB[@]}" -At -c "select count(*) from public.refund_events where refund_id='${refund_id}'")"
allocations="$("${DB[@]}" -At -c "select coalesce(sum(amount_minor),0) from public.refund_allocations where refund_id='${refund_id}'")"
if [[ "$status" != "settled" || "$journals" != "1" || "$events" != "3" || "$allocations" != "5000" ]]; then
  cat /tmp/refund-race-b.log /tmp/refund-race-c.log
  echo "Refund race invariant failed: status=$status journals=$journals events=$events allocations=$allocations" >&2
  exit 1
fi
echo "Concurrent refund settlement race passed: one settlement, one journal, exact allocation and one audit transition."
