#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)

"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',false); select pg_sleep(0.35); select public.admin_complete_refund_request('78000000-0000-0000-0000-000000000006','REFUND-PAYOUT-RACE-001','Provider confirmed while payout settles')" >/tmp/ref-payout-refund.log 2>&1 &
p1=$!
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000002',false); select pg_sleep(0.35); select public.admin_review_seller_payout((select id from public.seller_payout_requests where seller_id='11000000-0000-0000-0000-000000000001' and amount_minor=7000 and seller_note='Refund/payout lock race; exact pre-refund Seller Payable balance' and status='approved' order by created_at desc limit 1),'mark_paid',null,'REFUND-PAYOUT-RACE-TRANSFER-001')" >/tmp/ref-payout-settle.log 2>&1 &
p2=$!
set +e
wait "$p1"; s1=$?
wait "$p2"; s2=$?
set -e

if [[ "$s1" -ne 0 ]]; then
  cat /tmp/ref-payout-refund.log /tmp/ref-payout-settle.log
  echo "Refund completion must succeed in either serialized order." >&2
  exit 1
fi

refund_status=$("${DB[@]}" -At -c "select status from public.refund_requests where id='78000000-0000-0000-0000-000000000006'")
payout_status=$("${DB[@]}" -At -c "select status from public.seller_payout_requests where seller_id='11000000-0000-0000-0000-000000000001' and amount_minor=7000 and seller_note='Refund/payout lock race; exact pre-refund Seller Payable balance' order by created_at desc limit 1")
refund_journal=$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_type='customer_refund' and reference_id='78000000-0000-0000-0000-000000000006'")
payout_journal=$("${DB[@]}" -At -c "select count(*) from public.ledger_transactions where reference_type='seller_payout' and reference_id=(select id from public.seller_payout_requests where seller_id='11000000-0000-0000-0000-000000000001' and amount_minor=7000 and seller_note='Refund/payout lock race; exact pre-refund Seller Payable balance' order by created_at desc limit 1)")
seller_balance=$("${DB[@]}" -At -c "select coalesce(sum(e.credit_minor-e.debit_minor),0) from public.ledger_entries e join public.ledger_accounts a on a.id=e.account_id where a.seller_id='11000000-0000-0000-0000-000000000001' and a.account_type='liability' and a.currency='BDT' and a.is_active")

if [[ "$refund_status" != "completed" || "$refund_journal" != "1" ]]; then
  cat /tmp/ref-payout-refund.log /tmp/ref-payout-settle.log
  echo "Refund side invariant failed: refund=$refund_status refund_journals=$refund_journal" >&2
  exit 1
fi

if [[ "$payout_status" == "paid" ]]; then
  if [[ "$s2" -ne 0 || "$payout_journal" != "1" || "$seller_balance" != "-500" ]]; then
    cat /tmp/ref-payout-refund.log /tmp/ref-payout-settle.log
    echo "Payout-first serialization must post one payout journal and leave -500 Seller Payable debt; got status=$payout_status journals=$payout_journal balance=$seller_balance" >&2
    exit 1
  fi
elif [[ "$payout_status" == "approved" ]]; then
  if [[ "$s2" -eq 0 || "$payout_journal" != "0" || "$seller_balance" != "6500" ]] || ! grep -q "Seller payable ledger balance is insufficient" /tmp/ref-payout-settle.log; then
    cat /tmp/ref-payout-refund.log /tmp/ref-payout-settle.log
    echo "Refund-first serialization must block the 7000 payout, preserve approval, and leave 6500 payable; got status=$payout_status journals=$payout_journal balance=$seller_balance" >&2
    exit 1
  fi
else
  cat /tmp/ref-payout-refund.log /tmp/ref-payout-settle.log
  echo "Unexpected payout state after serialized race: $payout_status" >&2
  exit 1
fi

echo "Refund/payout lock race passed: payout-first may create recoverable -500 debt; refund-first correctly blocks the underfunded payout."
