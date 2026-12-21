#!/usr/bin/env bash
set -euo pipefail
export PGPASSWORD=postgres
DB=(psql -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 -X -q)
SELLER_ID=11000000-0000-0000-0000-000000000001
BUYER_ID=21000000-0000-0000-0000-000000000002
ADMIN_A=22000000-0000-0000-0000-000000000001
ADMIN_B=22000000-0000-0000-0000-000000000002
LISTING_ID=73000000-0000-0000-0000-000000000001
PRODUCT_ID=72000000-0000-0000-0000-000000000003

# Isolated pending service listing for the seller-deactivation race.
"${DB[@]}" -c "insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status)
 values ('$LISTING_ID','$SELLER_ID','Concurrency listing','concurrency-listing','A test product summary','A test product description for concurrency checks','test',2500,'BDT','service','pending_review')
 on conflict(id) do update set status='pending_review'"

# Admin A deactivation holds the profile row. Admin B's approval must wait,
# observe the committed inactive state, and reject instead of publishing.
"${DB[@]}" -c "begin; set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_A',false); update public.profiles set is_active=false where id='$SELLER_ID'; select pg_sleep(2); commit" >/tmp/takiyahub-seller-lock-a.log 2>&1 &
lock_pid=$!
sleep 0.35
set +e
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_B',false); select public.review_product_listing('$LISTING_ID',true,null)" >/tmp/takiyahub-seller-lock-b.log 2>&1
approval_status=$?
set -e
wait "$lock_pid"
if [[ $approval_status -eq 0 ]]; then
 cat /tmp/takiyahub-seller-lock-a.log /tmp/takiyahub-seller-lock-b.log
 echo "Listing approval passed despite concurrent seller deactivation" >&2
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
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_A',false); update public.profiles set is_active=true where id='$SELLER_ID'"

# Buyer deactivation holds the customer profile row. Order creation must wait,
# observe inactive status, and reject without creating an unpaid order.
before=$("${DB[@]}" -At -c "select count(*) from public.orders where customer_id='$BUYER_ID'")
"${DB[@]}" -c "begin; set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_A',false); update public.profiles set is_active=false where id='$BUYER_ID'; select pg_sleep(2); commit" >/tmp/takiyahub-buyer-lock-a.log 2>&1 &
lock_pid=$!
sleep 0.35
set +e
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$BUYER_ID',false); select public.create_order('[{\\"product_id\\":\\"$PRODUCT_ID\\",\\"quantity\\":1}]'::jsonb)" >/tmp/takiyahub-buyer-lock-b.log 2>&1
order_status=$?
set -e
wait "$lock_pid"
if [[ $order_status -eq 0 ]]; then
 cat /tmp/takiyahub-buyer-lock-a.log /tmp/takiyahub-buyer-lock-b.log
 echo "Order creation passed despite concurrent buyer deactivation" >&2
 exit 1
fi
if ! grep -q "Active customer account required" /tmp/takiyahub-buyer-lock-b.log; then
 cat /tmp/takiyahub-buyer-lock-b.log
 echo "Order race failed for an unexpected reason" >&2
 exit 1
fi
after=$("${DB[@]}" -At -c "select count(*) from public.orders where customer_id='$BUYER_ID'")
if [[ "$after" != "$before" ]]; then echo "Rejected buyer race left an order row: before=$before after=$after" >&2; exit 1; fi
"${DB[@]}" -c "set role authenticated; select set_config('request.jwt.claim.role','authenticated',false); select set_config('request.jwt.claim.sub','$ADMIN_A',false); update public.profiles set is_active=true where id='$BUYER_ID'"
echo "Profile-state concurrency regressions passed: seller listing approval and buyer order creation fail closed after concurrent deactivation."
