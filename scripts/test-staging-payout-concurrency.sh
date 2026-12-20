#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

# The preceding runtime test leaves exactly 2,000 paisa payable.
# Two distinct 1,500-paisa payouts together exceed that shared balance.
"${DB[@]}" -c "insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked) values ('00000000-0000-0000-0000-000000000001','test-payout-race-0001',1500,'provider','***9991'),('00000000-0000-0000-0000-000000000001','test-payout-race-0002',1500,'provider','***9992')"
payout_id_b="$("${DB[@]}" -At -c "select id from public.payouts where idempotency_key='test-payout-race-0001'")"
payout_id_c="$("${DB[@]}" -At -c "select id from public.payouts where idempotency_key='test-payout-race-0002'")"
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false); select public.admin_review_payout('${payout_id_b}','approved','Race test approval B',null); select public.admin_review_payout('${payout_id_c}','approved','Race test approval C',null)"

# Finance Admin B and C race to settle different payout rows for the same seller.
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false); select pg_sleep(0.2); select public.admin_review_payout('${payout_id_b}','paid','Race settlement by B','https://proof.example/race-b-123')" >/tmp/staging-payout-race-b.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false); select pg_sleep(0.2); select public.admin_review_payout('${payout_id_c}','paid','Race settlement by C','https://proof.example/race-c-123')" >/tmp/staging-payout-race-c.log 2>&1 &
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

paid_count="$("${DB[@]}" -At -c "select count(*) from public.payouts where id in ('${payout_id_b}','${payout_id_c}') and status='paid'")"
approved_count="$("${DB[@]}" -At -c "select count(*) from public.payouts where id in ('${payout_id_b}','${payout_id_c}') and status='approved'")"
journals="$("${DB[@]}" -At -c "select count(*) from public.journal_entries where idempotency_key in ('seller-payout:${payout_id_b}','seller-payout:${payout_id_c}')")"
events="$("${DB[@]}" -At -c "select count(*) from public.payout_events where payout_id in ('${payout_id_b}','${payout_id_c}')")"
reviews="$("${DB[@]}" -At -c "select count(*) from public.payout_reviews where payout_id in ('${payout_id_b}','${payout_id_c}')")"
payable_balance="$("${DB[@]}" -At -c "select coalesce(sum(jl.credit_paisa-jl.debit_paisa),0) from public.journal_lines jl join public.ledger_accounts la on la.id=jl.account_id where la.owner_user_id='00000000-0000-0000-0000-000000000001' and la.account_type='liability'")"
if [[ "$paid_count" != "1" || "$approved_count" != "1" || "$journals" != "1" || "$events" != "5" || "$reviews" != "3" || "$payable_balance" != "500" ]]; then
  cat /tmp/staging-payout-race-b.log /tmp/staging-payout-race-c.log
  echo "Staging distinct-payout race invariant failed: paid=$paid_count approved=$approved_count journals=$journals events=$events reviews=$reviews payable=$payable_balance" >&2
  exit 1
fi
echo "Staging distinct-payout race passed: one of two 1,500-paisa payouts settled; remaining seller payable=$payable_balance paisa."
