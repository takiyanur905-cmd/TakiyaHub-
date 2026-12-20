const fs = require('node:fs');

const path = 'supabase/tests/full_schema_payout_runtime.sql';
if (!fs.existsSync(path)) {
  console.error('Full-schema payout runtime test is missing');
  process.exit(1);
}
const sql = fs.readFileSync(path, 'utf8');
const required = [
  ['non-admin seller cannot approve a payout', 'seller unexpectedly invoked payout approval'],
  ['non-admin rejection is checked at the RPC boundary', 'Admin permission required'],
  ['duplicate external transfer reference is rejected', 'duplicate transfer reference unexpectedly accepted'],
  ['duplicate-reference failure uses unique violation SQLSTATE', "sqlstate<>'23505'"],
  ['failed duplicate-reference settlement preserves approved state', "status from public.seller_payout_requests where id='60000000-0000-0000-0000-000000000003')<>'approved'"],
  ['failed duplicate-reference settlement rolls back ledger journal', "reference_id='60000000-0000-0000-0000-000000000003')<>0"],
  ['failed duplicate-reference settlement does not add paid event', "payout_request_id='60000000-0000-0000-0000-000000000003')<>2"]
];
const failures = required.filter(([label, phrase]) => !sql.includes(phrase)).map(([label]) => label);
if (failures.length) {
  console.error('Extended payout runtime coverage check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Extended payout runtime coverage source checks passed; PostgreSQL execution remains required.');
