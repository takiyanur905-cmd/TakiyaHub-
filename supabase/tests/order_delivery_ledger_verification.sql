-- TakiyaHub order/delivery/accounting staging checks.
-- Run after migrations 001 through 005. These are inspection queries plus
-- manual test cases; they are NOT a substitute for separate JWT-based tests.
-- Use staging only and never use real customer funds.

-- 1) Verify required tables, bucket privacy, currency capture and RLS.
select c.relname,c.relrowsecurity
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public'
  and c.relname in ('orders','order_items','payment_records','product_files','ledger_accounts','ledger_transactions','ledger_entries','order_status_events')
order by c.relname;

select id,name,public,file_size_limit
from storage.buckets where id='takiya-product-files';

select column_name,data_type,column_default
from information_schema.columns
where table_schema='public' and table_name='payment_records'
  and column_name in ('amount_minor','currency','status');

-- 2) Inspect RPC privileges. Browser roles must not execute payment posting.
select routine_name,grantee,privilege_type
from information_schema.routine_privileges
where routine_schema='public'
  and routine_name in ('create_order','cancel_unpaid_order','get_entitled_product_file','record_verified_order_payment')
order by routine_name,grantee;

-- 3) Inspect storage policies and ledger immutability triggers.
select policyname,cmd,roles
from pg_policies where schemaname='storage' and tablename='objects'
  and policyname like 'takiyah_private_%' order by policyname;

select trigger_name,event_manipulation
from information_schema.triggers
where event_object_schema='public'
  and event_object_table in ('ledger_transactions','ledger_entries')
  and trigger_name like 'ledger_%_immutable'
order by event_object_table,trigger_name;

-- 4) Manual role-based tests with actual JWTs:
-- CUSTOMER:
--   * create_order([{product_id:<published product>,quantity:1}]) creates pending_payment.
--   * Altering a submitted price/seller ID is impossible because the RPC accepts only product_id/quantity.
--   * Unpublished product, own product, duplicate product IDs, invalid quantity, inactive user, seller role fail.
--   * cancel_unpaid_order succeeds only for the caller's own pending_payment order.
--   * Customer cannot insert/update orders or payment_records directly.
-- SELLER:
--   * Upload a file only under <owned product UUID>/<filename>, max 50 MiB.
--   * Cannot read another seller's object or any buyer's order.
--   * Product approval fails for digital_file until a product_files row exists.
-- CUSTOMER ENTITLEMENT:
--   * Before payment, get_entitled_product_file and storage download fail.
--   * After a staging-only verified payment has been recorded by a trusted test backend,
--     only the purchasing customer can obtain a short-lived signed download URL.
-- ADMIN:
--   * Can review listings and inspect payment/ledger data, but cannot mutate ledger history.
-- PAYMENT BACKEND:
--   * Verify provider webhook signature, provider reference, currency, amount and idempotency
--     outside the database before calling record_verified_order_payment with service_role.
--   * Duplicate webhook retry with the same provider reference returns the existing payment row.
--   * A different reference for an already-paid order fails.
--   * Never expose service_role to browser clients.
-- LEDGER:
--   * Verify every order_payment journal has total debits equal to total credits.
--   * UPDATE/DELETE against ledger_transactions or ledger_entries must fail.
--   * Verify seller payable credits plus commission revenue credit equal payment clearing debit.
--   * Do not test payouts/refunds until separately implemented and independently reviewed.

-- 5) Reconciliation query (admin/service role in staging):
select lt.reference_id as order_id,
       sum(le.debit_minor) as debits_minor,
       sum(le.credit_minor) as credits_minor,
       sum(le.debit_minor)=sum(le.credit_minor) as balanced
from public.ledger_transactions lt
join public.ledger_entries le on le.transaction_id=lt.id
where lt.reference_type='order_payment'
group by lt.reference_id
order by lt.created_at desc;

-- 6) Seller order visibility: call get_seller_order_items() with a seller JWT.
--   * Returned rows must all have order_items.seller_id equal to auth.uid().
--   * Customer and inactive seller sessions must be rejected.
--   * Returned columns must not include buyer contact details or other sellers' line items.
-- 7) Admin order fulfilment (migration 004): paid -> processing/completed and processing -> completed succeed;
--   * pending_payment/cancelled/refunded transitions fail; status event row is created for each valid change.

-- 8) Admin audit notes: after admin_advance_order(..., p_note), verify the note
--    is visible only to an admin in order_status_events. Customer and seller reads fail.
