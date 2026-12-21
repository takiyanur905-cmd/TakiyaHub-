const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const migrationsDir = 'supabase/migrations';
const files = fs.readdirSync(migrationsDir)
  .filter(x => /^(?:20261220(?:000[1-9]00|001000)|20261221100000)_.*\.sql$/.test(x))
  .sort();
const sql = files.map(x => fs.readFileSync(migrationsDir + '/' + x, 'utf8')).join('\n');
const failures = [];

const requiredMigration = '20261221100000_order_refund_lifecycle.sql';
if (!files.includes(requiredMigration)) failures.push('forward-only refund lifecycle migration 20261221100000 is missing from the reviewed source set');
for (const rpc of ['request_order_refund', 'cancel_order_refund_request', 'admin_review_order_refund', 'confirm_order_refund_settlement', 'record_verified_order_refund']) {
  if (!sql.includes(rpc)) failures.push('refund lifecycle migration is missing RPC: ' + rpc);
}
for (const rpc of ['request_order_refund', 'cancel_order_refund_request', 'admin_review_order_refund']) {
  if (!app.includes(rpc)) failures.push('frontend refund request/review integration is missing RPC: ' + rpc);
}
if (!app.includes('data-request-refund') || !app.includes('data-cancel-refund') ||
    !app.includes('adminRefundQueue')) {
  failures.push('customer refund request/cancel or admin review UI is missing');
}
if (!html.includes('ক্রেতার রিফান্ড অনুরোধ')) {
  failures.push('admin refund review queue is missing from the page');
}
if (!html.includes('পেমেন্ট গেটওয়ে দিয়ে টাকা ফেরত পাঠানো বা settlement এখানে হয় না')) {
  failures.push('admin UI must clearly distinguish refund approval from provider settlement');
}
if (!/auth\.role\(\)\s+is\s+distinct\s+from\s+'service_role'/i.test(sql)) {
  failures.push('trusted provider settlement must remain service-role restricted');
}
if (!/refund_settlement_confirmations/i.test(sql) ||
    !/confirm_order_refund_settlement/i.test(sql)) {
  failures.push('independent authenticated settlement confirmer is not enforced');
}
if (!/e\.credit_minor\s*>\s*0/.test(sql) || /a\.seller_id\s+is\s+not\s+null\s+or\s+a\.code\s*=\s*'4000'/i.test(sql)) {
  failures.push('refund allocator must include every positive original payment credit component');
}
if (!/update\s+public\.orders\s+set\s+status\s*=\s*'refunded'/i.test(sql)) {
  failures.push('full refund must move the order to refunded and preserve lifecycle consistency');
}

if (!/timezone\('Asia\/Dhaka',\s*now\(\)\)[\s\S]*?interval '7 days'/i.test(sql) ||
    !/Refund request deadline has passed/.test(sql)) {
  failures.push('refund requests must enforce the inclusive seven-calendar-day Asia/Dhaka deadline');
}

if (!/order_item_id\s+uuid\s+not null/i.test(sql) ||
    !/p_order_item_id\s+uuid/i.test(sql) ||
    !/rr\.order_item_id\s*=\s*oi\.id/i.test(sql)) {
  failures.push('refund requests and digital download entitlements must be scoped to a specific order item');
}

if (failures.length) {
  console.error('Refund release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Refund workflow contract passed: customer requests/cancellation and admin review are wired; provider settlement remains a separately gated backend operation.');
