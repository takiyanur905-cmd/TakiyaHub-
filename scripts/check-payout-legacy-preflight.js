const fs = require('node:fs');
const path = 'supabase/ops/payout_legacy_read_only_preflight.sql';
if (!fs.existsSync(path)) {
  console.error('Payout legacy preflight guard: file missing');
  process.exit(1);
}
const raw = fs.readFileSync(path, 'utf8');
const sql = raw
  .replace(/--[^\\n]*/g, '')
  .replace(/\\/\\*[\\s\\S]*?\\*\\//g, '')
  .trim();
const statements = sql.split(';').map(x => x.trim()).filter(Boolean);
const failures = [];
if (statements.length !== 2) failures.push('preflight must contain exactly the two reviewed SELECT statements');
for (let i = 0; i < statements.length; i++) {
  if (!/^select\\b/i.test(statements[i])) failures.push('statement ' + (i + 1) + ' is not a SELECT');
  if (/\\b(insert|update|delete|merge|alter|drop|truncate|create|grant|revoke|call|do|execute|copy|refresh)\\b/i.test(statements[i])) {
    failures.push('statement ' + (i + 1) + ' contains a mutation or execution keyword');
  }
}
for (const phrase of ['Every legacy approved/paid/rejected row requires evidence-backed disposition', 'Never manufacture approved_by, paid_by, rejected_by']) {
  if (!raw.includes(phrase)) failures.push('safety warning missing: ' + phrase);
}
if (failures.length) {
  console.error('Payout legacy preflight guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Payout legacy preflight guard passed: exactly two SELECT-only statements; no database mutation is present.');
