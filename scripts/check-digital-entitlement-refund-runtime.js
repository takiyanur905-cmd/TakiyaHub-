const fs = require('node:fs');
const test = fs.readFileSync('supabase/tests/digital_entitlement_refund_runtime.sql', 'utf8');
const workflow = fs.readFileSync('.github/workflows/quality.yml', 'utf8');
const checks = [
  ['partial refund keeps access', /completed partial refund below line total must retain access/],
  ['full refund revokes line', /all its order lines are fully refunded/],
  ['same product separate lines', /75000000-0000-0000-0000-000000000001[\\s\\S]*75000000-0000-0000-0000-000000000002/],
  ['different products isolated', /product B must remain accessible while its own line remains paid/],
  ['idempotent replay', /exact refund completion replay duplicated or lost the ledger journal/],
  ['changed proof rejected', /already completed with different provider details/],
  ['non-settlement states retain access', /rejected, failed or cancelled refund records must not revoke product B access/],
  ['runtime test wired to CI', /supabase\\/tests\\/digital_entitlement_refund_runtime\\.sql/],
  ['entitlement and Storage drafts wired', /20261221_line_aware_digital_entitlement_refunds\\.sql[\\s\\S]*20261221_digital_deliverables_storage_boundary\\.sql/],
];
const failures = checks.filter(([_, re]) => !re.test(test + '\\n' + workflow));
if (failures.length) { for (const [name] of failures) console.error('FAIL:', name); process.exit(1); }
console.log('Digital entitlement/refund runtime coverage contract passed (source-level only; PostgreSQL execution is separate).');
