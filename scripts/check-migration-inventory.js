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
  '20261220000900_seller_payout_requests.sql',
  '20261220001000_seller_payout_maker_checker.sql',
  '20261220001100_profiles_self_update_column_grants.sql',
  '20261220001200_seller_application_legal_documents.sql',
  '20261221080816_seller_net_payable_accounting.sql',
  '20261221080926_product_storage_mime_allowlist.sql',
  '20261221081000_seller_application_live_object_guard.sql',
  '20261221081100_product_listing_live_object_guard.sql',
  '20261222000100_account_lifecycle_controls.sql',
  '20261222000200_account_deletion_worker_lease.sql',
  '20261222000400_account_lifecycle_worker_token_privacy.sql',
  '20261222000500_account_lifecycle_client_write_privileges.sql'
]);

const actual = fs.readdirSync(migrationDir).filter(name => name.endsWith('.sql')).sort();
const missing = [...expected].filter(name => !actual.includes(name));
const extra = actual.filter(name => !expected.has(name));

const malformedSql = actual.filter(name => {
  const sql = fs.readFileSync(migrationDir + '/' + name, 'utf8');
  const quoteCount = (sql.match(/\$\$/g) || []).length;
  return quoteCount % 2 !== 0 || /^as \$$/m.test(sql) || /^end \$;$/m.test(sql);
});

if (missing.length || extra.length || malformedSql.length) {
  console.error('MIGRATION RELEASE GATE: BLOCKED');
  if (missing.length) console.error('Missing expected migrations:', missing.join(', '));
  if (extra.length) console.error('Unexpected SQL migrations outside the expected inventory:', extra.join(', '));
  if (malformedSql.length) console.error('Malformed or unbalanced SQL function delimiters:', malformedSql.join(', '));
  console.error('Do not apply migrations until Supabase migration history and live schema are reconciled.');
  process.exit(1);
}

console.log('Migration inventory matches the expected twenty-file list. This check does not establish independent review or hosted migration reconciliation.');
