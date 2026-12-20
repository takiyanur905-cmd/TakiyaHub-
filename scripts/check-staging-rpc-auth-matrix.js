const fs = require('node:fs');
const assert = require('node:assert/strict');

const report = fs.readFileSync(
  'docs/STAGING_SECURITY_DEFINER_RPC_AUTHORIZATION_MATRIX_2026-12-21.md',
  'utf8'
);

const adminSection = report.split('### Admin / privileged workflows (16)')[1]?.split('### User / seller / commerce workflows (16)')[0];
const userSection = report.split('### User / seller / commerce workflows (16)')[1]?.split('## Identity-helper review')[0];

assert.ok(adminSection, 'Admin RPC matrix section must exist');
assert.ok(userSection, 'User/seller RPC matrix section must exist');

const countRows = (section) => (section.match(/^\| `[^\n]+` \|/gm) || []).length;
assert.equal(countRows(adminSection), 16, 'Admin/privileged matrix must enumerate 16 RPCs');
assert.equal(countRows(userSection), 16, 'User/seller matrix must enumerate 16 RPCs');

for (const required of [
  'Authenticated-callable SECURITY DEFINER functions: **32**',
  'Anon-callable among those functions: **0**',
  'Functions without a fixed `search_path` setting: **0**',
  'admin_complete_refund',
  'admin_review_payout',
  'list_published_digital_products',
  'No live SQL DDL/DML',
  'runtime negative/positive authorization matrix'
]) {
  assert.ok(report.includes(required), `Authorization report missing required evidence: ${required}`);
}

console.log('Staging SECURITY DEFINER RPC authorization report contract: PASS (16 admin + 16 user/seller RPC rows)');
