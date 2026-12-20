const fs = require('node:fs');

const migrationDir = 'supabase/migrations';
const expected = new Set([
  '20261220000100_core_marketplace.sql',
  '20261220000200_security_hardening.sql',
  '20261220000300_orders_delivery_ledger.sql',
  '20261220000400_admin_order_operations.sql',
  '20261220000500_seller_order_view.sql',
  '20261220000600_admin_bootstrap_guard.sql',
  '20261220000700_storage_object_approval_guard.sql',
  '20261220000800_seller_payable_summary.sql',
  '20261220000900_seller_payout_requests.sql'
]);

const actual = fs.readdirSync(migrationDir).filter(name => name.endsWith('.sql')).sort();
const missing = [...expected].filter(name => !actual.includes(name));
const extra = actual.filter(name => !expected.has(name));

if (missing.length || extra.length) {
  console.error('MIGRATION RELEASE GATE: BLOCKED');
  if (missing.length) console.error('Missing reviewed migrations:', missing.join(', '));
  if (extra.length) console.error('Unreviewed/legacy SQL migrations:', extra.join(', '));
  console.error('Do not apply migrations until Supabase migration history and live schema are reconciled.');
  process.exit(1);
}

console.log('Migration inventory matches the reviewed nine-file allowlist.');
