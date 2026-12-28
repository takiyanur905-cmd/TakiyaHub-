'use strict';

const fs = require('node:fs');

const delivery = fs.readFileSync(
  'supabase/ops/drafts/combined_refund_delivery_item_schema_candidate.sql',
  'utf8'
);
const refundRequest = fs.readFileSync(
  'supabase/ops/drafts/refund_item_allocation_request_rpc_2026-12-21.sql',
  'utf8'
);

const failures = [];
function functionBody(source, signature, nextMarker) {
  const start = source.indexOf(signature);
  if (start < 0) {
    failures.push(`Missing function: ${signature}`);
    return '';
  }
  const end = source.indexOf(nextMarker, start);
  if (end < 0) {
    failures.push(`Missing end marker after: ${signature}`);
    return source.slice(start);
  }
  return source.slice(start, end);
}
function ordered(body, patterns, label) {
  let cursor = -1;
  for (const pattern of patterns) {
    const next = body.search(pattern);
    if (next < 0 || next <= cursor) {
      failures.push(`${label}: required lock/check sequence missing or reordered: ${pattern}`);
      return;
    }
    cursor = next;
  }
}

const grant = functionBody(
  delivery,
  'create or replace function public.record_digital_access_grant(',
  'revoke all on function public.record_digital_access_grant'
);
ordered(grant, [
  /from public\.orders where id=v_order_id for update/i,
  /where id=p_order_item_id and order_id=v_order.id for update/i,
  /from public\.payment_records[\s\S]*?v_order\.currency/i,
  /from public\.refund_request_items rri[\s\S]*?rr\.status in \('requested','approved','completed'\)/i,
  /insert into public\.digital_access_grants/i
], 'Digital access grant');

const request = functionBody(
  refundRequest,
  'create or replace function public.request_order_refund_items(',
  'revoke all on function public.request_order_refund_items'
);
ordered(request, [
  /from public\.payment_records[\s\S]*?for update/i,
  /from public\.orders[\s\S]*?for update/i,
  /perform oi\.id from public\.order_items[\s\S]*?order by oi\.id for update/i,
  /from public\.digital_access_grants dag/i,
  /insert into public\.refund_requests/i
], 'Refund request');

const productionGrant = fs.readFileSync(
  'supabase/migrations/20261228140000_item_scoped_digital_access_grant.sql',
  'utf8'
);
const productionStart = productionGrant.indexOf('create or replace function public.record_digital_access_grant(');
const productionEnd = productionGrant.indexOf('revoke all on function public.record_digital_access_grant', productionStart);
const productionBody = productionStart >= 0 && productionEnd > productionStart
  ? productionGrant.slice(productionStart, productionEnd) : '';
if (!productionBody) failures.push('Missing production item-scoped digital access grant function');
ordered(productionBody, [
  /from public\.orders[\s\S]*?for update/i,
  /from public\.order_items[\s\S]*?for update/i,
  /from public\.payment_records[\s\S]*?v_order\.currency/i,
  /from public\.refund_request_items rri[\s\S]*?rr\.status in \('requested','approved','completed'\)/i,
  /insert into public\.digital_access_grants/i
], 'Production digital access grant');


if (failures.length) {
  console.error(failures.join('\n'));
  process.exit(1);
}
console.log('Refund/digital-delivery lock protocol static checks passed.');
console.log('Note: this guards source ordering; it is not a two-session concurrency proof.');
