#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
SELLER_ID=11000000-0000-0000-0000-000000000001
BUYER_ID=21000000-0000-0000-0000-000000000001
ADMIN_A=22000000-0000-0000-0000-000000000001
ADMIN_B=22000000-0000-0000-0000-000000000002
LISTING_ID=73000000-0000-0000-0000-000000000001
PRODUCT_ID=72000000-0000-0000-0000-000000000003

# Start an Admin deactivation transaction and wait until PostgreSQL confirms
# that it has completed the UPDATE and is holding the row lock in pg_sleep.
# This avoids relying on fixed client-startup sleeps, which are nondeterministic
# on hosted CI runners and can produce false-positive race results.
start_deactivation_lock() {
 local app_name="$1" profile_id="$2" log_file="$3"
 PGPASSWORD=postgres PGAPPNAME="$app_name" psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q \
   -c "begin;
       select set_config('request.jwt.claim.role','authenticated',false);
       select set_config('request.jwt.claim.sub','$ADMIN_A',false);
       do \$lock\$ begin
         update public.profiles set is_active=false where id='$profile_id';
         if not found then raise exception 'Expected profile row missing during deactivation: $profile_id'; end if;
       end \$lock\$;
       select pg_sleep(4);
       commit" >"$log_file" 2>&1 &
 LOCK_PID=$!
 for attempt in $(seq 1 100); do
   if ! kill -0 "$LOCK_PID" 2>/dev/null; then
     cat "$log_file" >&2
     echo "Deactivation transaction exited before acquiring its lock: $app_name" >&2
     return 1
   fi
   local active
   active=$("${DB[@]}" -At -c "select count(*) from pg_stat_activity
     where application_name='$app_name' and state='active' and wait_event='PgSleep' and query like '%pg_sleep(4)%'")
   if [[ "$active" == "1" ]]; then return 0; fi
   sleep 0.1
 done
 cat "$log_file" >&2
 echo "Timed out waiting for PostgreSQL to confirm the held row lock: $app_name" >&2
 kill "$LOCK_PID" 2>/dev/null || true
 return 1
}

# Isolated pending service listing for the seller-deactivation race.
"${DB[@]}" -c "insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
 values ('$LISTING_ID','$SELLER_ID','Concurrency listing','concurrency-listing','A test product summary','A test product description for concurrency checks','test',2500,'BDT','service','pending_review')
 on conflict(id) do update set status='pending_review'"

# Admin A deactivation holds the seller profile row. Start Admin B only after
# PostgreSQL confirms the lock is held; approval must wait and then reject.
start_deactivation_lock "takiya-seller-deactivation-lock" "$SELLER_ID" "/tmp/takiyahub-seller-lock-a.log"
set +e
started_ns=$(date +%s%N)
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_B',false); select public.review_product_listing('$LISTING_ID',true,null)" >/tmp/takiyahub-seller-lock-b.log 2>&1
approval_status=$?
elapsed_ms=$((($(date +%s%N)-started_ns)/1000000))
set -e
wait "$LOCK_PID"
if [[ $approval_status -eq 0 ]]; then
 cat /tmp/takiyahub-seller-lock-a.log /tmp/takiyahub-seller-lock-b.log
 echo "Listing approval passed despite concurrent seller deactivation" >&2
 exit 1
fi
if [[ "$elapsed_ms" -lt 1500 ]]; then
 echo "Seller approval did not wait on the held profile lock (elapsed ${elapsed_ms}ms)" >&2
 exit 1
fi
reason=$(cat /tmp/takiyahub-seller-lock-b.log)
if ! grep -q "Only an active approved seller can publish a listing" <<<"$reason"; then
 cat /tmp/takiyahub-seller-lock-b.log
 echo "Listing race failed for an unexpected reason" >&2
 exit 1
fi
state=$("${DB[@]}" -At -c "select status from public.products where id='$LISTING_ID'")
if [[ "$state" != "pending_review" ]]; then echo "Listing was changed despite seller deactivation: $state" >&2; exit 1; fi
# Restore seller before the independent buyer race.
"${DB[@]}" -c "select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_A',false); update public.profiles set is_active=true where id='$SELLER_ID'"

# Buyer deactivation holds the customer profile row. Start order creation only
# after the row lock is confirmed held; it must block, then reject as inactive.
before=$("${DB[@]}" -At -c "select count(*) from public.orders where customer_id='$BUYER_ID'")
start_deactivation_lock "takiya-buyer-deactivation-lock" "$BUYER_ID" "/tmp/takiyahub-buyer-lock-a.log"
set +e
started_ns=$(date +%s%N)
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$BUYER_ID',false); select public.create_order(jsonb_build_array(jsonb_build_object('product_id','$PRODUCT_ID','quantity',1)))" >/tmp/takiyahub-buyer-lock-b.log 2>&1
order_status=$?
elapsed_ms=$((($(date +%s%N)-started_ns)/1000000))
set -e
wait "$LOCK_PID"
if [[ $order_status -eq 0 ]]; then
 cat /tmp/takiyahub-buyer-lock-a.log /tmp/takiyahub-buyer-lock-b.log
 echo "Order creation passed despite concurrent buyer deactivation" >&2
 exit 1
fi
if [[ "$elapsed_ms" -lt 1500 ]]; then
 echo "Order creation did not wait on the held buyer profile lock (elapsed ${elapsed_ms}ms)" >&2
 exit 1
fi
if ! grep -q "Active customer account required" /tmp/takiyahub-buyer-lock-b.log; then
 cat /tmp/takiyahub-buyer-lock-b.log
 echo "Buyer race failed for an unexpected reason" >&2
 exit 1
fi
after=$("${DB[@]}" -At -c "select count(*) from public.orders where customer_id='$BUYER_ID'")
if [[ "$after" != "$before" ]]; then echo "Rejected buyer race left an order row: before=$before after=$after" >&2; exit 1; fi
"${DB[@]}" -c "select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_A',false); update public.profiles set is_active=true where id='$BUYER_ID'"
echo "Profile-state concurrency regressions passed: seller listing approval and buyer order creation block on profile locks, then fail closed after concurrent deactivation."
