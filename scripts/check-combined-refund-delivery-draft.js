const fs = require('node:fs');

const path = 'supabase/ops/drafts/combined_refund_delivery_item_schema_candidate.sql';
const sql = fs.readFileSync(path, 'utf8');
const failures = [];

function requireText(value, message) {
  if (!sql.includes(value)) failures.push(message);
}

const serviceEvents = sql.indexOf('create table if not exists public.service_delivery_events');
const digitalGrants = sql.indexOf('create table if not exists public.digital_access_grants');
const refundRequests = sql.indexOf('create table if not exists public.refund_requests');
const refundItems = sql.indexOf('create table if not exists public.refund_request_items');
const requestRpc = sql.indexOf('create or replace function public.request_order_refund_items');
const completeRpc = sql.indexOf('create or replace function public.admin_complete_order_refund');

if (!(serviceEvents >= 0 && digitalGrants > serviceEvents &&
      refundRequests > digitalGrants && refundItems > refundRequests &&
      requestRpc > refundItems && completeRpc > requestRpc)) {
  failures.push('Combined draft dependency order must be delivery evidence, refund tables, item allocation, request RPC, then item-level completion RPC');
}

requireText("add column if not exists delivery_type_snapshot text not null default 'unknown'", 'Historical delivery type must fail closed as unknown');
requireText("check (delivery_type_snapshot in ('digital_file','service','unknown'))", 'Delivery type snapshot allowlist is missing');
requireText('create unique index if not exists service_delivery_one_start_uq', 'Service start event must be unique');
requireText('create unique index if not exists service_delivery_one_complete_uq', 'Service completion event must be unique');
requireText('create table if not exists public.digital_access_grants', 'Digital access grant evidence table is missing');
requireText("coalesce(auth.jwt()->>'role','') is distinct from 'service_role'", 'Digital grant RPC must require trusted backend JWT role');
if (sql.includes("current_setting('request.jwt.claim.role'")) failures.push('Avoid deprecated/manual request JWT claim setting for backend role authorization');
requireText("delivery_type_snapshot='unknown'", 'Unknown historic delivery must remain ineligible');
requireText("values(v_customer,'pending_payment','BDT',v_subtotal::bigint,0,v_subtotal::bigint)", 'Checkout must preserve the approved zero-commission contract');

requireText('public.calculate_refund_item_seller_net_deltas(v_refund.id)', 'Completion must consume item-specific Seller NET deltas');
requireText('v_refund.approved_by=v_actor', 'Completion must enforce a different administrator from the approver');
requireText('if v_delta_total<>v_refund.amount_minor then', 'Seller NET reversal must equal the exact customer refund amount');
requireText('insert into public.refund_seller_adjustments(', 'Completion must persist seller-specific refund adjustments');
requireText('public.ledger_transaction_is_balanced(v_refund_tx)', 'Completion must verify the refund journal is balanced');
requireText('commission_minor stores total Seller NET, not a Marketplace fee', 'The legacy commission field semantics must be documented for the zero-fee Seller NET contract');
requireText('or v_order.commission_minor<>v_payment.amount_minor then', 'Refund completion must reconcile the legacy Seller NET total to the captured payment');
if (sql.includes('or v_order.commission_minor<>0 then')) {
  failures.push('Refund completion must not treat the legacy Seller NET total as a Marketplace fee amount');
}
requireText("update public.payment_records", 'Completion must update captured payment refund state');
requireText('revoke all on function public.admin_complete_order_refund(uuid,text,text,text)', 'Refund completion EXECUTE must be revoked from API roles');
requireText('from public,anon,authenticated,service_role;', 'Refund completion must also be revoked from service_role');
if (/grant execute on function public\.admin_complete_order_refund/i.test(sql)) {
  failures.push('Refund completion must not have an EXECUTE grant while release flags remain off');
}
if (!sql.includes('grant execute on function public.request_order_refund_items(uuid,jsonb,text)')) failures.push('Authenticated customer item-level refund request RPC must remain available in the draft');
if (!sql.includes('revoke all on function public.request_order_refund(uuid,bigint,text)')) failures.push('Legacy amount-only refund request API must be revoked');
if (/grant execute on function public\.request_order_refund\(uuid,bigint,text\)/i.test(sql)) {
  failures.push('Legacy amount-only refund request API must not have an EXECUTE grant');
}
requireText('grant execute on function public.admin_review_order_refund(uuid,text,text)', 'Admin refund review RPC must remain available for controlled review');

if (failures.length) {
  console.error('Combined refund/delivery release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Combined refund/delivery guard passed: item-level allocation precedes maker-checker completion, Seller NET deltas reconcile, and completion remains ungranted.');
