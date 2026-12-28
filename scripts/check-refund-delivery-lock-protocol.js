'use strict';
const fs = require('node:fs');
const failures = [];
function functionBody(source, signature, nextMarker) {
  const start = source.indexOf(signature);
  if (start < 0) { failures.push(`Missing function: ${signature}`); return ''; }
  const end = source.indexOf(nextMarker, start);
  if (end < 0) { failures.push(`Missing end marker after: ${signature}`); return source.slice(start); }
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
const productionGrant = fs.readFileSync('supabase/migrations/20261228140000_item_scoped_digital_access_grant.sql','utf8');
const grant = functionBody(productionGrant,'create or replace function public.record_digital_access_grant(','revoke all on function public.record_digital_access_grant');
ordered(grant, [
  /from public\.orders[\s\S]*?for update/i,
  /select \* into v_item[\s\S]*?from public\.order_items[\s\S]*?where id=p_order_item_id[\s\S]*?for update/i,
  /from public\.payment_records[\s\S]*?v_order\.currency/i,
  /from public\.refund_request_items rri[\s\S]*?rr\.status in \('requested','approved','completed'\)/i,
  /not exists \(\s*select 1 from public\.refund_request_items legacy_allocation/i,
  /insert into public\.digital_access_grants/i
], 'Production digital access grant');
const refundSource = fs.readFileSync('supabase/ops/drafts/refund_item_allocation_request_rpc_2026-12-21.sql','utf8');
const request = functionBody(refundSource,'create or replace function public.request_order_refund_items(','revoke all on function public.request_order_refund_items');
ordered(request, [
  /from public\.payment_records[\s\S]*?for update/i,
  /from public\.orders[\s\S]*?for update/i,
  /perform oi\.id from public\.order_items[\s\S]*?order by oi\.id for update/i,
  /from public\.digital_access_grants dag/i,
  /insert into public\.refund_requests/i
], 'Refund request');
if (failures.length) { console.error(failures.join('\n')); process.exit(1); }
console.log('Production item-scoped digital grant and refund lock-order checks passed.');
console.log('Runtime two-session race tests remain the concurrency proof.');
