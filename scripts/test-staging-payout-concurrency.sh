#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

# Fund this isolated race-test payout with a separate, balanced NET earning.
# The preceding lifecycle test has already paid out its own 5,000-paisa balance.
"${DB[@]}" -c "insert into public.journal_entries(idempotency_key,source_type,description) values('fixture-seller-race-net-earning-7500','seller_earning','Concurrent payout race NET earnings') on conflict(idempotency_key) do nothing"
"${DB[@]}" -c "insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa) select e.id,a.id,0,7500 from public.journal_entries e cross join public.ledger_accounts a where e.idempotency_key='fixture-seller-race-net-earning-7500' and a.account_code='seller_payable_00000000000000000000000000000001' and not exists (select 1 from public.journal_lines l where l.journal_entry_id=e.id and l.account_id=a.id)"
"${DB[@]}" -c "insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa) select e.id,a.id,7500,0 from public.journal_entries e cross join public.ledger_accounts a where e.idempotency_key='fixture-seller-race-net-earning-7500' and a.account_code='cash_clearing' and not exists (select 1 from public.journal_lines l where l.journal_entry_id=e.id and l.account_id=a.id)"

# Prepare a new payout and approve it as Finance Admin A.
"${DB[@]}" -c "insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked) values ('00000000-0000-0000-0000-000000000001','test-payout-race-0001',7500,'provider','***9999')"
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
if [[ "$status" != "paid" || "$journals" != "1" || "$events" != "3" || "$reviews" != "2" ]]; then
  cat /tmp/staging-payout-race-b.log /tmp/staging-payout-race-c.log
  echo "Staging race invariant failed: status=$status journals=$journals events=$events reviews=$reviews" >&2
  exit 1
fi
echo "Staging concurrent settlement race passed: one payer, one journal, one paid transition."
