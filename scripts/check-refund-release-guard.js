const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const migrationsDir = 'supabase/migrations';
const files = fs.readdirSync(migrationsDir).filter(x => /^20261220000[1-9]00_.*\.sql$/.test(x));
const sql = files.map(x => fs.readFileSync(migrationsDir + '/' + x, 'utf8')).join('\n');
const failures = [];

if (!html.includes('Refund এখনো চালু নয়')) failures.push('admin UI must clearly state that refunds are not enabled');
if (!/const REFUND_UI_ENABLED = false;/.test(app)) {
  failures.push('refund UI must remain disabled until the additive database lifecycle passes release gates');
}
if (!/if\(!REFUND_UI_ENABLED\) await loadAdminRefundQueue\(\); else/.test(app)
    || !/if\(!REFUND_UI_ENABLED\)\{say\('refundCustomerMsg'/.test(app)
    || !/if\(!REFUND_UI_ENABLED\)return;/.test(app)) {
  failures.push('customer and admin refund mutations must fail closed while the feature flag is off');
}
if (!/request_order_refund/.test(app) || !/admin_complete_refund_request/.test(app)
    || !/customer_cancel_refund_request/.test(app) || !/admin_mark_refund_failed/.test(app)) {
  failures.push('refund UI does not cover the required customer/admin RPC lifecycle');
}
if (/create\s+or\s+replace\s+function\s+public\.[a-z0-9_]*refund[a-z0-9_]*/i.test(sql)) {
  failures.push('active migration inventory unexpectedly contains a refund RPC; it requires a separately reviewed lifecycle');
}
if (!/refunded/i.test(sql)) failures.push('status vocabulary should retain the reviewed refunded terminal state without implying a complete refund workflow');

if (failures.length) {
  console.error('Refund release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Refund release guard passed: refund UI and RPC lifecycle are present but fail-closed behind REFUND_UI_ENABLED=false.');
