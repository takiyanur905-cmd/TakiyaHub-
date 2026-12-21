const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const migrationsDir = 'supabase/migrations';
const files = fs.readdirSync(migrationsDir).filter(x => /^\d{14}_.+\.sql$/.test(x));
const sql = files.map(x => fs.readFileSync(migrationsDir + '/' + x, 'utf8')).join('\n');
const failures = [];

// Customer request and Admin review are visible, but external settlement remains fail-closed.
if (!html.includes('অনুরোধ জমা মানেই টাকা ফেরত নয়')) failures.push('customer UI must clarify that submitting a refund request does not send money');
if (!html.includes('completion বন্ধ')) failures.push('admin UI must state that refund completion remains disabled');
if (!app.includes("request_order_refund")) failures.push('customer refund request must call the reviewed request RPC');
if (!app.includes("admin_review_order_refund")) failures.push('Admin refund review must call the reviewed maker/checker review RPC');
if (!/const\s+REFUND_COMPLETION_ENABLED\s*=\s*false\s*;/.test(app)) {
  failures.push('refund completion must remain explicitly disabled in the frontend');
}
if (!/if\s*\(!REFUND_COMPLETION_ENABLED\)/.test(app) || !app.includes('admin_complete_order_refund')) {
  failures.push('external refund completion RPC must be guarded by the disabled release flag');
}
if (!app.includes('const REFUND_REQUESTS_ENABLED = false;')) failures.push('refund request/review UI must remain disabled until the Live refund schema is deployed and reviewed');
if (!app.includes("if(!REFUND_REQUESTS_ENABLED){panel.classList.add('hidden');return;}")) failures.push('customer refund panel must be hidden before any Live refund table query');
if (!app.includes("if(REFUND_REQUESTS_ENABLED){")) failures.push('Admin refund queue query must be behind the explicit disabled feature flag');
if (!app.includes("if(!REFUND_REQUESTS_ENABLED){say('refundMsg'")) failures.push('customer refund submission handler must fail closed');
if (!app.includes("if(!REFUND_REQUESTS_ENABLED){say('adminMsg'")) failures.push('Admin refund review handler must fail closed');

if (/data-refund-complete\s*=/.test(html)) failures.push('HTML must not expose an enabled refund-completion action');
if (/create\s+or\s+replace\s+function\s+public\.(?:request_order_refund|admin_review_order_refund|admin_complete_order_refund)\s*\(/i.test(sql)) {
  failures.push('active migration inventory unexpectedly contains a refund RPC; the lifecycle remains review-draft only');
}
if (!/refunded/i.test(sql)) failures.push('status vocabulary should retain the reviewed refunded terminal state');

if (failures.length) {
  console.error('Refund release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Refund UI guard passed: customer requests and Admin review are present; external completion remains disabled and refund SQL remains draft-only.');
