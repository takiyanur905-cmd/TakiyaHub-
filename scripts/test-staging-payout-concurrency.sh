#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

# The preceding runtime test leaves exactly 2,000 paisa payable.
# Race a 1,000-paisa payout so exactly one settlement can consume it.
"${DB[@]}" -c "insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked) values ('00000000-0000-0000-0000-000000000001','test-payout-race-0001',1000,'provider','***9999')"
payout_id="$("${DB[@]}" -At -c "select id from public.payouts where idempotency_key='test-payout-race-0001'")"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false); select public.admin_review_payout('${payout_id}','approved','Race test approval',null)"

# Finance Admin B and C race to settle the same approved payout.
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false); select pg_sleep(0.2); select public.admin_review_payout('${payout_id}','paid','Race settlement by B','https://proof.example/race-b-123')" >/tmp/staging-payout-race-b.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false); select pg_sleep(0.2); select public.admin_review_payout('${payout_id}','paid','Race settlement by C','https://proof.example/race-c-123')" >/tmp/staging-payout-race-c.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e
if [[ $s1 -eq 0 && $s2 -eq 0 ]] || [[ $s1 -ne 0 && $s2 -ne 0 ]]; then
  cat /tmp/staging-payout-race-b.log /tmp/staging-payout-race-c.log
  echo "Expected exactly one concurrent staging settlement to succeed; got $s1 and $s2" >&2
  exit 1
fi

status="$("${DB[@]}" -At -c "select status from public.payouts where id='${payout_id}'")"
journals="$("${DB[@]}" -At -c "select count(*) from public.journal_entries where idempotency_key='seller-payout:${payout_id}'")"
events="$("${DB[@]}" -At -c "select count(*) from public.payout_events where payout_id='${payout_id}'")"
reviews="$("${DB[@]}" -At -c "select count(*) from public.payout_reviews where payout_id='${payout_id}'")"
payable_balance="$("${DB[@]}" -At -c "select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0) from public.journal_lines jl join public.ledger_accounts la on la.id=jl.account_id where la.owner_user_id='00000000-0000-0000-0000-000000000001' and la.account_type='liability'")"
if [[ "$status" != "paid" || "$journals" != "1" || "$events" != "3" || "$reviews" != "2" || "$payable_balance" != "1000" ]]; then
  cat /tmp/staging-payout-race-b.log /tmp/staging-payout-race-c.log
  echo "Staging race invariant failed: status=$status journals=$journals events=$events reviews=$reviews" >&2
  exit 1
fi
echo "Staging concurrent settlement race passed: one payer, one journal, one paid transition; remaining seller payable=$payable_balance paisa."
