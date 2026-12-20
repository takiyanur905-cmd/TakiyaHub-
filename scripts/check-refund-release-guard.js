const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const migrationsDir = 'supabase/migrations';
const files = fs.readdirSync(migrationsDir).filter(x => /^20261220000[1-9]00_.*\\.sql$/.test(x));
const sql = files.map(x => fs.readFileSync(migrationsDir + '/' + x, 'utf8')).join('\\n');
const failures = [];

if (!html.includes('Refund এখনো চালু নয়')) {
  failures.push('admin UI must clearly state that refunds are not enabled');
}
if (/rpc\\(['"][^'"]*refund[^'"]*['"]/.test(app) || /data-(?:approve-)?refund/.test(app)) {
  failures.push('frontend must not expose a refund action before the refund lifecycle is implemented');
}
if (/create\\s+or\\s+replace\\s+function\\s+public\\.[a-z0-9_]*refund[a-z0-9_]*/i.test(sql)) {
  failures.push('active migration inventory unexpectedly contains a refund RPC; it requires a separately reviewed lifecycle');
}
if (!/refunded/i.test(sql)) {
  failures.push('status vocabulary should retain the reviewed refunded terminal state without implying a complete refund workflow');
}

if (failures.length) {
  console.error('Refund release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Refund release guard passed: no refund action is exposed; refund processing remains disabled pending an approved lifecycle.');
