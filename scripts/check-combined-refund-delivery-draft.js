const fs = require('node:fs');

const path = 'supabase/ops/drafts/combined_delivery_refund_request_review_2026-12-21.sql';
const requestPath = 'supabase/ops/drafts/refund_item_allocation_request_rpc_2026-12-21.sql';
const sql = fs.readFileSync(path, 'utf8');
const requestSql = fs.readFileSync(requestPath, 'utf8');
const failures = [];

function requireText(value, message) {
  if (!sql.includes(value)) failures.push(message);
}

const serviceEvents = sql.indexOf('create table if not exists public.service_delivery_events');
const digitalGrants = sql.indexOf('create table if not exists public.digital_access_grants');
const refundRequests = sql.indexOf('create table if not exists public.refund_requests');
const requestRpc = sql.indexOf('create or replace function public.request_order_refund');
const completeRpc = sql.indexOf('create or replace function public.admin_complete_order_refund');

if (!(serviceEvents >= 0 && digitalGrants > serviceEvents && refundRequests > digitalGrants && requestRpc > refundRequests && completeRpc > requestRpc)) {
  failures.push('Combined draft dependency order must be service events, digital grants, refund tables, then refund RPCs');
}

requireText("add column if not exists delivery_type_snapshot text not null default 'unknown'", 'Historical delivery type must fail closed as unknown');
requireText("check (delivery_type_snapshot in ('digital_file','service','unknown'))", 'Delivery type snapshot allowlist is missing');
requireText('create unique index if not exists service_delivery_one_start_uq', 'Service start event must be unique');
requireText('create unique index if not exists service_delivery_one_complete_uq', 'Service completion event must be unique');
requireText('create table if not exists public.digital_access_grants', 'Digital access grant evidence table is missing');
requireText("coalesce(auth.jwt()->>'role','') is distinct from 'service_role'", 'Digital grant RPC must require trusted backend JWT role');
if (sql.includes("current_setting('request.jwt.claim.role'")) failures.push('Avoid deprecated/manual request JWT claim setting for backend role authorization');
requireText('delivery_type_snapshot=\'unknown\'', 'Unknown historic delivery must remain ineligible');
requireText("values(v_customer,'pending_payment','BDT',v_subtotal::bigint,0,v_subtotal::bigint)", 'Checkout must preserve the approved zero-commission contract');
requireText('v_item_seller_net::numeric*(v_prior_refunded+v_current_delta)::numeric', 'Item-level Seller NET reversal must use immutable item Seller NET snapshots and cumulative nearest-paisa rounding');
requireText('oi.seller_net_minor is null', 'Refund reversal must fail closed when the item Seller NET snapshot is missing');
requireText('v_cumulative_target:=round(', 'Fractional minor-unit Seller NET reversals must use the approved cumulative nearest-paisa rounding policy');
requireText('v_prior_reversed<>round(', 'Prior completed Seller NET reversals must reconcile before applying the next cumulative delta');
requireText('return query select v_seller_id,v_current_delta', 'Each item-level refund must return its own seller NET reversal without merging seller balances');
requireText('oi.delivery_type_snapshot<>rri.delivery_type_snapshot', 'Admin review must revalidate immutable delivery-type snapshots');
requireText('rri.eligibility_class<>v_refund.review_class', 'Admin review must revalidate each allocation eligibility class');
const sellerNetHelperStart = sql.indexOf('create or replace function public.calculate_refund_item_seller_net_deltas');
const sellerNetHelperEnd = sql.indexOf('revoke all on function public.calculate_refund_item_seller_net_deltas', sellerNetHelperStart);
const sellerNetHelper = sellerNetHelperStart >= 0 && sellerNetHelperEnd > sellerNetHelperStart
  ? sql.slice(sellerNetHelperStart, sellerNetHelperEnd)
  : '';
for (const guard of [
  'oi.delivery_type_snapshot is distinct from rri.delivery_type_snapshot',
  "rri.delivery_type_snapshot='unknown'",
  'rri.eligibility_class is distinct from v_refund.review_class',
]) {
  if (!sellerNetHelper.includes(guard)) failures.push('Internal Seller NET helper must fail closed on allocation snapshot mismatch: ' + guard);
}
requireText("raise exception 'Refund completion is disabled until item-level Seller NET reversal, maker-checker, and provider execution are independently released'", 'Refund completion must hard-fail closed');
requireText('revoke all on function public.admin_complete_order_refund(uuid,text,text,text)', 'Refund completion EXECUTE must be revoked');
if (/grant execute on function public\.admin_complete_order_refund/i.test(sql)) {
  failures.push('Refund completion must not have an EXECUTE grant');
}
if (!requestSql.includes("rr.status in ('requested','approved','completed')") ||
    !requestSql.includes('v_payment.amount_minor-v_reserved_payment')) {
  failures.push('Item-level refund requests must reserve the remaining captured payment balance across all active item requests');
}
if (!requestSql.includes('jsonb_array_length(p_allocations)<>1') ||
    !requestSql.includes('Each refund request must target exactly one order item')) {
  failures.push('Each customer refund request must be restricted to exactly one order item');
}
if (!requestSql.includes("oi.delivery_type_snapshot='digital_file'") ||
    !requestSql.includes('Digital product refund requests must be submitted within 7 days')) {
  failures.push('The seven-day deadline must apply to digital items even in exception review');
}
if (!sql.includes('Digital product refund request was filed after the seven-day deadline')) {
  failures.push('Admin review must independently revalidate the seven-day digital-product deadline');
}
if (!sql.includes('where rri.refund_request_id=v_refund.id)<>1') ||
    !sql.includes('v_allocation_count<>1')) {
  failures.push('Admin review and Seller NET helper must reject requests containing more than one item');
}
if (!requestSql.includes('grant execute on function public.request_order_refund_items(uuid,jsonb,text)')) failures.push('Authenticated customer item-level refund request RPC must remain available');
if (!requestSql.includes('revoke all on function public.request_order_refund(uuid,bigint,text)')) failures.push('Legacy amount-only refund request API must be revoked');
if (/grant execute on function public\\.request_order_refund\\(uuid,bigint,text\\)/i.test(requestSql)) {
  failures.push('Legacy amount-only refund request API must not have an EXECUTE grant');
}
requireText('grant execute on function public.admin_review_order_refund(uuid,text,text)', 'Admin refund review RPC must remain available for controlled review');
requireText('refund_requests_review_metadata_check', 'Refund approval/rejection attribution constraint is missing');
requireText('refund_requests_completion_metadata_check', 'Refund completion evidence and attribution constraint is missing');

if (failures.length) {
  console.error('Combined refund/delivery release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Combined refund/delivery guard passed: dependencies ordered, historical delivery fails closed, and refund completion is unreachable and ungranted.');
