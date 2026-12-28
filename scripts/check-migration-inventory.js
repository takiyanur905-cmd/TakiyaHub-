const fs = require('node:fs');

const migrationDir = 'supabase/migrations';
const expected = new Set([
  '20261221230508_core_marketplace.sql',
  '20261221230510_security_hardening.sql',
  '20261221230512_orders_delivery_ledger.sql',
  '20261221230514_admin_order_operations.sql',
  '20261221230516_seller_order_view.sql',
  '20261221230518_admin_bootstrap_guard.sql',
  '20261221230520_storage_object_approval_guard.sql',
  '20261221230522_seller_payable_summary.sql',
  '20261221230524_seller_payout_requests.sql',
  '20261221230534_seller_payout_maker_checker.sql',
  '20261221230536_profiles_self_update_column_grants.sql',
  '20261221230538_seller_application_legal_documents.sql',
  '20261221230542_seller_net_payable_accounting.sql',
  '20261221230544_product_storage_mime_allowlist.sql',
  '20261221230546_seller_application_live_object_guard.sql',
  '20261221230549_product_listing_live_object_guard.sql',
  '20261222203109_account_lifecycle_controls.sql',
  '20261222203112_client_table_privilege_hardening.sql',
  '20261222203114_seller_product_client_write_grants.sql',
  '20261223004834_restrict_service_role_rpc_execution.sql',
  '20261223005002_harden_public_function_default_privileges.sql',
  '20261223025702_database_access_hardening.sql',
  '20261223025734_align_digital_entitlement_payment_validation.sql',
  '20261223031243_restrict_service_role_internal_helpers.sql',
  '20261223031409_revoke_service_role_from_internal_refund_helper.sql',
  '20261223044730_fix_public_catalog_profile_rls.sql',
  '20261223045725_restrict_profile_updates_to_self.sql',
  '20261223045817_admin_workflow_rpc_only_guards.sql',
  '20261223045856_fail_closed_digital_delivery_and_payout_settlement.sql',
  '20261223045958_revoke_service_role_from_user_lifecycle_rpcs.sql',
  '20261223052003_consolidate_account_lifecycle_insert_policy.sql',
  '20261223115543_account_deletion_worker_atomic_lease.sql',
  '20261223130714_item_level_refund_delivery.sql',
  '20261223101736_add_admin_fk_indexes_concurrently.sql',
  '20261223130714_item_level_refund_delivery.sql',
  '20261223131659_refund_delivery_fk_indexes.sql',
  '20261223131937_worker_claims_explicit_deny_policy.sql',
  '20261225160000_product_file_content_validation.sql',
  '20261225160001_portpos_payment_attempts.sql',
  '20261225170000_atomic_portpos_ipn_finalization.sql',
  '20261225170718_tighten_product_file_mime_allowlist.sql',
  '20261227120000_restore_private_product_file_read_policy.sql',
  '20261228140000_item_scoped_digital_access_grant.sql',
  '20261228150000_lock_submitted_digital_storage.sql',
  '20261228170000_fail_closed_product_file_malware_scan_gate.sql',
  '20261223131659_refund_delivery_fk_indexes.sql',
  '20261223131937_worker_claims_explicit_deny_policy.sql',
  '20261225160000_product_file_content_validation.sql',
  '20261225160001_portpos_payment_attempts.sql',
  '20261225170000_atomic_portpos_ipn_finalization.sql',
  '20261225170718_tighten_product_file_mime_allowlist.sql',
  '20261227120000_restore_private_product_file_read_policy.sql',
  '20261228140000_item_scoped_digital_access_grant.sql',
  '20261228150000_lock_submitted_digital_storage.sql',
  '20261228170000_fail_closed_product_file_malware_scan_gate.sql'
]);

const actual = fs.readdirSync(migrationDir).filter(name => name.endsWith('.sql')).sort();
const duplicateExpected = expected.filter((name, index) => expected.indexOf(name) !== index);
const expectedSet = new Set(expected);
const missing = [...expectedSet].filter(name => !actual.includes(name));
const extra = actual.filter(name => !expectedSet.has(name));

const malformedSql = actual.filter(name => {
  const sql = fs.readFileSync(migrationDir + '/' + name, 'utf8');
  const quoteCount = (sql.match(/\$\$/g) || []).length;
  return quoteCount % 2 !== 0 || /^as \$$/m.test(sql) || /^end \$;$/m.test(sql);
});

if (duplicateExpected.length || missing.length || extra.length || malformedSql.length) {
  console.error('MIGRATION RELEASE GATE: BLOCKED');
  if (duplicateExpected.length) console.error('Duplicate entries in reviewed migration allowlist:', [...new Set(duplicateExpected)].join(', '));
  if (missing.length) console.error('Missing reviewed migrations:', missing.join(', '));
  if (extra.length) console.error('Unreviewed/legacy SQL migrations:', extra.join(', '));
  if (malformedSql.length) console.error('Malformed or unbalanced SQL function delimiters:', malformedSql.join(', '));
  console.error('Do not apply migrations until Supabase migration history and live schema are reconciled.');
  process.exit(1);
}

console.log('Migration inventory matches the reviewed migration allowlist.');
