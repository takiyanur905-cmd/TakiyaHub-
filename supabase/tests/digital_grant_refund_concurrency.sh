#!/usr/bin/env bash
set -euo pipefail
: "\${PGHOST:?PGHOST is required}"
: "\${PGUSER:?PGUSER is required}"
: "\${PGDATABASE:?PGDATABASE is required}"
: "\${PGPASSWORD:?PGPASSWORD is required}"
psql_base=(psql -X -qAt -h "$PGHOST" -U "$PGUSER" -d "$PGDATABASE" -v ON_ERROR_STOP=1)

fixture() {
  "\${psql_base[@]}" -F ' ' -c "select order_id,payment_id,order_item_id from public.ci_grant_refund_race_fixture where scenario='$1'"
}
read -r order_g payment_g item_g < <(fixture grant_first)
read -r order_r payment_r item_r < <(fixture refund_first)
if [[ -z "\${order_g:-}" || -z "\${payment_g:-}" || -z "\${item_g:-}" || -z "\${order_r:-}" || -z "\${payment_r:-}" || -z "\${item_r:-}" ]]; then
  echo "Grant/refund race fixtures are missing" >&2; exit 1
fi

# Interleaving A: grant acquires the order lock before the refund RPC.
("\${psql_base[@]}" <<SQL
begin;
select id from public.orders where id='$order_g' for update;
select pg_sleep(1);
select set_config('request.jwt.claim.role','service_role',true);
select public.record_digital_access_grant('$item_g','ci-grant-wins-request-0001','ci-file-fingerprint-0001');
select pg_sleep(1);
commit;
SQL
) >/tmp/ci-grant-wins.log 2>&1 &
grant_pid=$!
sleep 0.25
"\${psql_base[@]}" <<SQL >/tmp/ci-refund-after-grant.log
begin;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000098',true);
select public.request_order_refund_items(
 '$payment_g',
 jsonb_build_array(jsonb_build_object('order_item_id','$item_g','amount_minor',5000)),
 'CI concurrent grant-first interleaving'
);
commit;
SQL
wait "$grant_pid"
review_class=$("\${psql_base[@]}" -c "select rr.review_class from public.refund_requests rr join public.refund_request_items rri on rri.refund_request_id=rr.id where rri.order_item_id='$item_g' order by rr.created_at desc limit 1")
if [[ "$review_class" != "exception_review" ]]; then
  echo "Grant-first serialization must classify refund as exception_review; got '$review_class'" >&2
  cat /tmp/ci-grant-wins.log /tmp/ci-refund-after-grant.log; exit 1
fi

# Interleaving B: refund acquires payment+order locks and commits its
# reservation before the waiting grant can proceed. That grant must fail.
("\${psql_base[@]}" <<SQL
begin;
select id from public.payment_records where id='$payment_r' for update;
select id from public.orders where id='$order_r' for update;
select pg_sleep(1);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000098',true);
select public.request_order_refund_items(
 '$payment_r',
 jsonb_build_array(jsonb_build_object('order_item_id','$item_r','amount_minor',5000)),
 'CI concurrent refund-first interleaving'
);
select pg_sleep(1);
commit;
SQL
) >/tmp/ci-refund-wins.log 2>&1 &
refund_pid=$!
sleep 0.25
if "\${psql_base[@]}" <<SQL >/tmp/ci-grant-after-refund.log 2>&1
begin;
select set_config('request.jwt.claim.role','service_role',true);
select public.record_digital_access_grant('$item_r','ci-grant-after-refund-0001','ci-file-fingerprint-0002');
commit;
SQL
then
  echo "Refund-first serialization unexpectedly allowed a new access grant" >&2
  wait "$refund_pid" || true
  cat /tmp/ci-refund-wins.log /tmp/ci-grant-after-refund.log; exit 1
fi
wait "$refund_pid"
if ! grep -qi "refund is reserved or under review" /tmp/ci-grant-after-refund.log; then
  echo "Grant was denied for an unexpected reason in refund-first serialization" >&2
  cat /tmp/ci-grant-after-refund.log; exit 1
fi
grant_count=$("\${psql_base[@]}" -c "select count(*) from public.digital_access_grants where order_item_id='$item_r'")
if [[ "$grant_count" != "0" ]]; then
  echo "Refund-first item unexpectedly has an access grant: $grant_count" >&2; exit 1
fi
echo "Two-session digital grant vs refund race passed: grant-first => exception_review; refund-first => grant denied."
