-- TakiyaHub read-only financial reconciliation diagnostics.
-- Requires migrations 001-009 to have been applied to a dedicated staging database.
-- Every statement below is SELECT-only. Do not edit ledger history to "fix" a mismatch.
-- Run as a trusted database operator; restrict access to the result set (financial data).
--
-- Amounts are BDT minor units (poisha). A mismatch is a stop-and-investigate signal,
-- not permission to post an adjustment. This script does not implement refunds.

-- 1) Order header vs immutable order-line snapshots.
select
  o.id as order_id, o.order_number, o.status, o.currency,
  o.subtotal_minor, coalesce(sum(oi.line_total_minor),0)::bigint as item_total_minor,
  o.total_minor, count(oi.id) as line_count
from public.orders o
left join public.order_items oi on oi.order_id=o.id
group by o.id
having o.subtotal_minor <> coalesce(sum(oi.line_total_minor),0)
    or o.total_minor <> o.subtotal_minor
    or count(oi.id)=0
order by o.created_at;

-- 2) Payment record vs order status/amount/currency.
-- Refunded statuses are surfaced separately; do not treat a record as proof of a refund.
select
  p.id as payment_record_id, p.order_id, o.order_number, o.status as order_status,
  p.provider, p.provider_reference, p.amount_minor, o.total_minor,
  p.currency as payment_currency, o.currency as order_currency, p.status as payment_status
from public.payment_records p
join public.orders o on o.id=p.order_id
where p.amount_minor <> o.total_minor
   or p.currency <> o.currency
   or (p.status='verified' and o.status not in ('paid','processing','completed'))
   or (p.status in ('refunded','partially_refunded') and o.status <> 'refunded')
order by p.created_at;

-- 3) Any unbalanced journal transaction (must return zero rows).
select
  t.id as transaction_id, t.reference_type, t.reference_id, t.memo,
  coalesce(sum(e.debit_minor),0)::bigint as debits_minor,
  coalesce(sum(e.credit_minor),0)::bigint as credits_minor
from public.ledger_transactions t
left join public.ledger_entries e on e.transaction_id=t.id
group by t.id
having coalesce(sum(e.debit_minor),0) <> coalesce(sum(e.credit_minor),0)
order by t.created_at;

-- 4) Verified payment records without exactly one matching order-payment journal.
-- Expected result: zero rows. This checks journal presence and clearing debit amount.
select
  p.id as payment_record_id, p.order_id, p.provider_reference, p.amount_minor,
  count(distinct t.id) as payment_journal_count,
  coalesce(sum(e.debit_minor) filter (where a.code='1000'),0)::bigint as clearing_debit_minor
from public.payment_records p
left join public.ledger_transactions t
  on t.reference_type='order_payment' and t.reference_id=p.order_id
left join public.ledger_entries e on e.transaction_id=t.id
left join public.ledger_accounts a on a.id=e.account_id
where p.status='verified'
group by p.id
having count(distinct t.id) <> 1
    or coalesce(sum(e.debit_minor) filter (where a.code='1000'),0) <> p.amount_minor
order by p.created_at;

-- 5) Seller payable balances and open reservations.
-- Aggregate ledger and requests separately to avoid join fan-out/double counting.
with payable as (
  select a.id as account_id, a.seller_id, a.code,
         coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint as ledger_payable_minor
  from public.ledger_accounts a
  left join public.ledger_entries e on e.account_id=a.id
  where a.seller_id is not null
  group by a.id, a.seller_id, a.code
), reservations as (
  select seller_id,
         coalesce(sum(amount_minor),0)::bigint as open_reserved_minor
  from public.seller_payout_requests
  where status in ('requested','approved')
  group by seller_id
)
select
  p.seller_id, p.code, p.ledger_payable_minor,
  coalesce(r.open_reserved_minor,0)::bigint as open_reserved_minor,
  (p.ledger_payable_minor-coalesce(r.open_reserved_minor,0))::bigint
    as available_after_reservations_minor
from payable p
left join reservations r on r.seller_id=p.seller_id
order by p.seller_id;

-- 6) Paid payout requests without a corresponding payout journal, or with a
-- mismatched seller-payable debit. Expected result: zero rows.
select
  r.id as payout_request_id, r.seller_id, r.amount_minor, r.transfer_reference,
  count(distinct t.id) as payout_journal_count,
  coalesce(sum(e.debit_minor) filter (where a.seller_id=r.seller_id),0)::bigint
    as seller_payable_debit_minor
from public.seller_payout_requests r
left join public.ledger_transactions t
  on t.reference_type='seller_payout' and t.reference_id=r.id
left join public.ledger_entries e on e.transaction_id=t.id
left join public.ledger_accounts a on a.id=e.account_id
where r.status='paid'
group by r.id
having count(distinct t.id) <> 1
    or coalesce(sum(e.debit_minor) filter (where a.seller_id=r.seller_id),0) <> r.amount_minor
order by r.paid_at;

-- 7) Summary counts for manual daily close.
select
  (select count(*) from public.orders where status='pending_payment') as pending_payment_orders,
  (select count(*) from public.payment_records where status='verified') as verified_payment_records,
  (select count(*) from public.seller_payout_requests where status in ('requested','approved')) as open_payout_requests,
  (select count(*) from public.seller_payout_requests where status='paid') as paid_payout_requests,
  (select count(*) from public.ledger_transactions) as posted_ledger_transactions;
