#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
USER_ID=89000000-0000-0000-0000-000000000001
REQUEST_ID=89100000-0000-0000-0000-000000000001
TOKEN_A=89200000-0000-0000-0000-000000000001
TOKEN_B=89300000-0000-0000-0000-000000000001
"${DB[@]}" -c "insert into auth.users(id,raw_user_meta_data) values ('$USER_ID','{}') on conflict(id) do nothing;
insert into public.account_lifecycle_requests(id,user_id,request_type,status,reason,scheduled_for)
values ('$REQUEST_ID','$USER_ID','deletion','approved','Concurrent worker lease test',now()-interval '31 days')
on conflict(id) do nothing"
PGAPPNAME=takiya-worker-lease-a "${DB[@]}" -c "begin;
select set_config('request.jwt.claim.role','service_role',false);
select public.claim_account_deletion('$REQUEST_ID','$TOKEN_A');
select pg_sleep(3);
commit" >/tmp/takiyahub-worker-lease-a.log 2>&1 &
LOCK_PID=$!
for attempt in $(seq 1 100); do
  active=$("${DB[@]}" -At -c "select count(*) from pg_stat_activity where application_name='takiya-worker-lease-a' and state='active' and wait_event='PgSleep' and query like '%pg_sleep(3)%'")
  [[ "$active" == "1" ]] && break
  if ! kill -0 "$LOCK_PID" 2>/dev/null; then cat /tmp/takiyahub-worker-lease-a.log >&2; exit 1; fi
  sleep 0.1
done
if [[ "${active:-0}" != "1" ]]; then echo "First worker did not hold the request row lock" >&2; exit 1; fi
set +e
second=$("${DB[@]}" -At -c "select set_config('request.jwt.claim.role','service_role',false); select coalesce(public.claim_account_deletion('$REQUEST_ID','$TOKEN_B')::text,'')" 2>/tmp/takiyahub-worker-lease-b.log | tail -n 1)
second_status=$?
set -e
wait "$LOCK_PID"
if [[ "$second_status" -ne 0 ]]; then cat /tmp/takiyahub-worker-lease-b.log >&2; exit 1; fi
if [[ -n "$second" ]]; then echo "Second worker unexpectedly acquired the active lease: $second" >&2; exit 1; fi
state=$("${DB[@]}" -At -c "select status||':'||worker_claim_token::text from public.account_lifecycle_requests where id='$REQUEST_ID'")
if [[ "$state" != "processing:$TOKEN_A" ]]; then echo "Unexpected lease state: $state" >&2; exit 1; fi
"${DB[@]}" -c "update public.account_lifecycle_requests set worker_claimed_until=now()-interval '1 second' where id='$REQUEST_ID'"
reclaimed=$("${DB[@]}" -At -c "select set_config('request.jwt.claim.role','service_role',false); select coalesce(public.claim_account_deletion('$REQUEST_ID','$TOKEN_B')::text,'')" 2>/dev/null | tail -n 1)
if [[ "$reclaimed" != "$USER_ID" ]]; then echo "Expired lease was not reclaimable: $reclaimed" >&2; exit 1; fi
echo "Account deletion worker lease concurrency passed: duplicate claim rejected; expired lease reclaimed."
