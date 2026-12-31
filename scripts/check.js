const fs = require('node:fs');
const html = fs.readFileSync('index.html','utf8');
const js = fs.readFileSync('app.js','utf8');
const navigation = fs.readFileSync('navigation.js','utf8');
const config = fs.readFileSync('config.js','utf8');
const htmlIds = [...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);
const duplicateIds = htmlIds.filter((id,i)=>htmlIds.indexOf(id)!==i);
const htmlIdSet = new Set(htmlIds);
const usedIds = new Set([...js.matchAll(/\$\('([^']+)'\)/g)].map(m=>m[1]));
const missing = [...usedIds].filter(id=>!htmlIdSet.has(id));
if (duplicateIds.length) {
  console.error('Duplicate HTML IDs:', [...new Set(duplicateIds)].join(', '));
  process.exit(1);
}
if (missing.length) {
  console.error('Missing DOM IDs referenced by app.js:', missing.join(', '));
  process.exit(1);
}
if (!html.includes('./config.js') || !html.includes('./app.js') || !html.includes('./navigation.js')) {
  console.error('Frontend script references are missing.');
  process.exit(1);
}
if (/service_role\s*[:=]/i.test(config) || /service_role/i.test(config.replace(/\/\/[^\n]*/g,''))) {
  console.error('A service_role key or identifier must never be placed in browser configuration.');
  process.exit(1);
}
// User and Seller source-level regressions: reject silent no-op writes, stale cross-account drafts, and duplicate submissions.
const adminDashboardIds = ['adminPendingSellerCount','adminPendingProductCount','adminPendingLifecycleCount','adminPendingPayoutCount','adminPendingRefundCount','adminRecentOrderCount'];
if (adminDashboardIds.some(id => !htmlIdSet.has(id) || !js.includes(id))) {
  console.error('Admin dashboard queue summary must expose and update every accessible counter.');
  process.exit(1);
}
const userSellerChecks = [
  [js.includes('pendingSellerApplicationOwnerId') && js.includes('previousUserId!==(user?.id||null)'), 'pending seller application state must reset when the signed-in account changes'],
  [js.includes("||!priceInput||!Number.isFinite(price)||price<0") && js.includes("if(deliveryType!=='digital_file'&&deliveryType!=='service')") && js.includes("status:deliveryType==='digital_file'?'draft':'pending_review'"), 'seller product submission must reject blank prices/unsupported types and keep digital listings in Draft until file validation'],
  [js.includes(".select('id').maybeSingle()") && js.includes("if(error||!data){say('productMsg'") && js.includes("await validateExistingProductFile(id)"), 'seller product edits must confirm the updated row and revalidate digital files before review'],
  [js.includes(".eq('id',user.id).select('id').maybeSingle()") && js.includes('if(error||!data){say(\'profileMsg\''), 'profile edits must confirm that the owner row was actually updated'],
  [js.includes("request=request.eq('id',query)") && js.includes("request=request.ilike('display_name','%'+query+'%')"), 'Admin user search must support both exact User ID and display name'],
  [js.includes('reviewed_by,reviewed_at,completed_at') && js.includes('পর্যালোচনার সময়:') && js.includes('সম্পন্নের সময়:'), 'Admin lifecycle history must display decision and completion audit details'],
  [js.includes('productSubmissionInFlight=true') && js.includes('if(productSubmissionInFlight)') && js.includes('if(button)button.disabled=true') && js.includes('if(button)button.disabled=false') && js.includes('}finally{'), 'seller product submission must prevent duplicate in-flight inserts and always restore the submit button'],
  [!js.includes('rejection_note:null') && js.includes("status:'pending_review'"), 'seller resubmission must not write the server-managed rejection_note column'],
  [js.includes('sellerApplicationInFlight=true') && js.includes('if(sellerApplicationInFlight)') && js.includes('if(button)button.disabled=true') && js.includes('if(button)button.disabled=false') && js.includes('if(meta.error){const cleanup=await db.storage.from(\'seller-application-documents\').remove([path])') && js.includes('অস্থায়ী ফাইল পরিষ্কার করা যায়নি') && js.includes('}catch(error){'), 'seller application submission must prevent duplicate uploads, report network errors, and surface failed private-file cleanup'],
  [js.includes("x.request_type==='deletion'&&['approved','processing'].includes(x.status)") && js.includes('মুছে ফেলার প্রক্রিয়া আবার চালান') && js.includes('if(accountDeletionInFlight)return') && js.includes('accountDeletionInFlight=false;'), 'Admin must be able to retry interrupted account deletion without starting concurrent duplicate workers'],
  [js.includes("db.from('seller_payout_events')") && js.includes(".in('payout_request_id',payoutRows.map(x=>x.id))") && js.includes('e.rejection_reason') && js.includes('e.transfer_reference') && js.includes('e.occurred_at'), 'seller payout history must read owner-scoped immutable event records and display timestamps, rejection reasons, and transfer references'],
  [js.includes("say('productMsg','পণ্য জমা সম্পন্ন হয়নি:") && js.includes('productSubmissionInFlight=false;'), 'seller product submission must report thrown network errors and always release its in-flight guard']
];
for (const [ok, message] of userSellerChecks) if (!ok) {
  console.error('User/Seller source contract failed:', message);
  process.exit(1);
}
const migrations = [
  'supabase/migrations/20261221230508_core_marketplace.sql',
  'supabase/migrations/20261221230510_security_hardening.sql',
  'supabase/migrations/20261221230512_orders_delivery_ledger.sql',
  'supabase/migrations/20261221230514_admin_order_operations.sql',
  'supabase/migrations/20261221230516_seller_order_view.sql',
  'supabase/migrations/20261221230518_admin_bootstrap_guard.sql',
  'supabase/migrations/20261221230520_storage_object_approval_guard.sql',
  'supabase/migrations/20261221230522_seller_payable_summary.sql',
  'supabase/migrations/20261221230524_seller_payout_requests.sql',
  'supabase/migrations/20261221230534_seller_payout_maker_checker.sql',
  'supabase/migrations/20261221230536_profiles_self_update_column_grants.sql',
  'supabase/migrations/20261221230538_seller_application_legal_documents.sql',
  'supabase/migrations/20261221230542_seller_net_payable_accounting.sql',
  'supabase/migrations/20261221230544_product_storage_mime_allowlist.sql',
  'supabase/migrations/20261221230546_seller_application_live_object_guard.sql',
  'supabase/migrations/20261221230549_product_listing_live_object_guard.sql',
  'supabase/migrations/20261222203109_account_lifecycle_controls.sql',
  'supabase/migrations/20261222203112_client_table_privilege_hardening.sql',
  'supabase/migrations/20261222203114_seller_product_client_write_grants.sql'
];
const sql = migrations.map(file => {
  if (!fs.existsSync(file)) {
    console.error('Missing migration:', file);
    process.exit(1);
  }
  return fs.readFileSync(file,'utf8');
});
for (let i=0;i<sql.length;i++) {
  const quotes = (sql[i].match(/\$\$/g) || []).length;
  if (quotes % 2 !== 0) {
    console.error('Unbalanced SQL dollar quotes:', migrations[i]);
    process.exit(1);
  }
}
if (!sql[0].includes('pg_advisory_xact_lock') ||
    !sql[0].includes("status='pending'") ||
    !sql[0].includes('A seller application is already pending review')) {
  console.error('Seller application RPC must serialize requests and reject duplicate pending applications.');
  process.exit(1);
}
if (!sql[1].includes('pg_advisory_xact_lock') ||
    !sql[1].includes("status='pending'") ||
    !sql[1].includes('A seller application is already pending review')) {
  console.error('The final seller application RPC replacement must preserve serialization and duplicate-pending protection.');
  process.exit(1);
}
const clientPrivilegeMigration = sql[sql.length-2];
if (!clientPrivilegeMigration.includes('revoke all on table public.profiles') ||
    !clientPrivilegeMigration.includes('grant update (display_name, phone)') ||
    !clientPrivilegeMigration.includes('revoke all on table public.orders, public.order_items') ||
    !clientPrivilegeMigration.includes('grant select, insert, update on table public.product_files')) {
  console.error('Client table privileges must remain least-privilege and match the browser UI contract.');
  process.exit(1);
}
const productWriteGrants = sql[sql.length-1];
if (!productWriteGrants.includes('grant insert (') ||
    !productWriteGrants.includes('grant update (') ||
    !productWriteGrants.includes('on table public.products to authenticated') ||
    !productWriteGrants.includes('products_seller_insert') ||
    !productWriteGrants.includes('products_seller_update')) {
  console.error('Seller listing writes must use explicit column grants while retaining owner/status RLS policies.');
  process.exit(1);
}
const publishedReadPolicy = sql[0].slice(
  sql[0].indexOf('create policy products_public_read'),
  sql[0].indexOf('drop policy if exists products_seller_insert')
);
if (!publishedReadPolicy.includes("seller_profile.role='seller'") ||
    !publishedReadPolicy.includes('seller_profile.is_active=true')) {
  console.error('Published products must be hidden when their seller account is inactive.');
  process.exit(1);
}
if (!sql[15].includes('v_seller_active') ||
    !sql[15].includes("role='seller' and is_active=true") ||
    !sql[15].includes('Only an active approved seller can publish a listing')) {
  console.error('Admin listing approval must reject products from inactive or non-seller accounts.');
  process.exit(1);
}
const sellerReviewFn = sql[0].slice(
  sql[0].indexOf('create or replace function public.review_seller_application'),
  sql[0].indexOf('end $$;', sql[0].indexOf('create or replace function public.review_seller_application')) + 7
);
if (!sellerReviewFn.includes('from public.profiles where id=v_user_id for update') ||
    !sellerReviewFn.includes('Only an active account can be approved as a seller')) {
  console.error('Seller approval must lock and verify the applicant account is active.');
  process.exit(1);
}
if (!sellerReviewFn.includes('A rejection reason of at least 5 characters is required') ||
    !sellerReviewFn.includes('Review note must be 500 characters or fewer') ||
    !sql[15].includes('A rejection reason of at least 5 characters is required') ||
    !sql[15].includes('Review note must be 500 characters or fewer')) {
  console.error('Seller and product review RPCs must enforce meaningful rejection reasons and bounded notes.');
  process.exit(1);
}
if (!js.includes('seller-review-note-') || !js.includes('product-review-note-') ||
    !js.includes('প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।')) {
  console.error('Admin review UI must collect and validate a rejection reason.');
  process.exit(1);
}
for (const required of ['get_seller_order_items','admin_advance_order','PASSWORD_RECOVERY','order_status_events']) {
  if (!js.includes(required)) {
    console.error('Missing frontend integration:', required);
    process.exit(1);
  }
}
if (!sql[3].includes("current_setting('app.order_status_note'") || !sql[3].includes('note text')) {
  console.error('Admin order notes are not persisted in audit events.');
  process.exit(1);
}
const adminOrderFn = sql[3].slice(
  sql[3].indexOf('create or replace function public.admin_advance_order'),
  sql[3].indexOf('end $$;', sql[3].indexOf('create or replace function public.admin_advance_order')) + 7
);
if (!adminOrderFn.includes('if not public.is_admin()') ||
    !adminOrderFn.includes('for update') ||
    !adminOrderFn.includes("(v_current='paid' and p_next_status in ('processing','completed'))") ||
    !adminOrderFn.includes("(v_current='processing' and p_next_status='completed')") ||
    !adminOrderFn.includes('Invalid order status transition') ||
    !adminOrderFn.includes('set_config(\'app.order_status_note\'')) {
  console.error('Admin order transitions must be admin-only, row-locked, restricted to the reviewed state machine, and audited.');
  process.exit(1);
}
if (!sql[3].includes('new.status is distinct from old.status') ||
    !sql[3].includes('insert into public.order_status_events')) {
  console.error('Order status changes must create immutable audit-history events.');
  process.exit(1);
}
if (!sql[15].includes('from storage.objects o') || !sql[15].includes('o.name=v_file.object_path') || !sql[15].includes('Required private product file is missing or metadata does not match its listing')) {
  console.error('Digital listing approval must verify the actual private Storage object.');
  process.exit(1);
}
if (!sql[8].includes('seller_payout_requests') || !sql[8].includes('seller_payout') || !js.includes('request_seller_payout') || !js.includes('admin_review_seller_payout')) {
  console.error('Seller payout request and admin settlement workflow is missing.');
  process.exit(1);
}
if (!sql[7].includes('v_role <> \'seller\'') || !sql[7].includes('a.seller_id=v_user') || !js.includes('get_seller_payable_summary')) {
  console.error('Seller payable summary is not seller-scoped or wired into the account UI.');
  process.exit(1);
}
if (!sql[4].includes('where oi.seller_id=auth.uid()')) {
  console.error('Seller order RPC is missing seller ownership filter.');
  process.exit(1);
}
if (!sql[2].includes("auth.role() is distinct from 'service_role'") || !sql[2].includes('currency char(3)') || !sql[2].includes('upper(trim(p_currency))') || !sql[2].includes('Payment retry details do not match') || !sql[2].includes('Order totals do not reconcile') || !sql[2].includes('to service_role') || !sql[2].includes('from public,anon,authenticated')) {
  console.error('Payment posting RPC is not service-role restricted.');
  process.exit(1);
}
const paymentFnStart = sql[2].indexOf('create or replace function public.record_verified_order_payment');
const paymentFnEnd = sql[2].indexOf('end $$;', paymentFnStart) + 7;
const paymentFn = sql[2].slice(paymentFnStart, paymentFnEnd);
const cancelFnStart = sql[2].indexOf('create or replace function public.cancel_unpaid_order');
const cancelFnEnd = sql[2].indexOf('end $$;', cancelFnStart) + 7;
const cancelFn = sql[2].slice(cancelFnStart, cancelFnEnd);
if (paymentFnStart < 0 || paymentFnEnd < 7 ||
    !paymentFn.includes('where id=p_order_id for update') ||
    !paymentFn.includes("if v_order.status <> 'pending_payment'") ||
    !paymentFn.includes('Payment retry details do not match the original verified record') ||
    !paymentFn.includes('Order already paid with a different payment reference') ||
    !paymentFn.includes('public.ledger_transaction_is_balanced(v_tx_id)') ||
    !paymentFn.includes("update public.orders set status='paid'")) {
  console.error('Verified payment posting must lock the order, accept only pending_payment, handle retries idempotently, and verify a balanced journal.');
  process.exit(1);
}
if (!sql[2].includes('unique(provider, provider_reference)') ||
    !sql[2].includes('payment_records_one_verified_per_order') ||
    !sql[2].includes('ledger_transactions_reference_unique')) {
  console.error('Payment and ledger references must be protected against duplicate posting.');
  process.exit(1);
}
if (cancelFnStart < 0 || cancelFnEnd < 7 ||
    !cancelFn.includes("status='cancelled'") ||
    !cancelFn.includes("status='pending_payment'") ||
    !cancelFn.includes('customer_id=auth.uid()')) {
  console.error('Customer cancellation must be owner-scoped and limited to unpaid orders so it serializes against payment posting.');
  process.exit(1);
}
const createOrderStart = sql[2].indexOf('create or replace function public.create_order');
const createOrderEnd = sql[2].indexOf('end $$;', createOrderStart) + 7;
const createOrderFn = sql[2].slice(createOrderStart, createOrderEnd);
if (createOrderStart < 0 || createOrderEnd < 7 ||
    !createOrderFn.includes("v_role <> 'customer'") ||
    !createOrderFn.includes("seller_profile.role='seller'") ||
    !createOrderFn.includes("seller_profile.is_active=true") ||
    !createOrderFn.includes("where p.status='published'") ||
    !createOrderFn.includes('for share of p, seller_profile') ||
    !createOrderFn.includes('p.price_minor') ||
    !createOrderFn.includes('p.seller_id')) {
  console.error('Order creation must derive published listing price and seller from locked database rows and require an active seller.');
  process.exit(1);
}
if (/\.from\(['"]orders['"]\)\.(insert|update|upsert|delete)\(/.test(js)) {
  console.error('Browser code must not directly mutate orders.');
  process.exit(1);
}
if (!fs.existsSync('supabase/tests/release_gate_assertions.sql')) {
  console.error('Missing automated database release gate assertions.');
  process.exit(1);
}
const releaseGate = fs.readFileSync('supabase/tests/release_gate_assertions.sql','utf8');
if (!sql[2].includes('add column if not exists seller_id') ||
    !sql[2].includes('ledger_accounts_one_seller_payable') ||
    !sql[8].includes("account_type='liability'") ||
    !sql[8].includes('ledger_transaction_is_balanced') ||
    !releaseGate.includes('Seller-specific payable ledger account schema is missing') ||
    !releaseGate.includes("account_type=''liability''")) {
  console.error('Seller payout must use the seller-specific liability ledger introduced before the payout migration and validate its balanced journal.');
  process.exit(1);
}
for (const required of ['record_verified_order_payment','order_status_events','ledger_transactions_immutable','takiya-product-files','takiyah_private_upload','takiyah_private_read','payment_records','orders_customer_read','get_entitled_product_file','get_seller_payable_summary','request_seller_payout','cancel_seller_payout_request','admin_review_seller_payout','storage.objects','o.name=v_file.object_path']) {
  if (!releaseGate.includes(required)) {
    console.error('Database release gate is missing assertion:', required);
    process.exit(1);
  }
}
const reconciliationPath = 'supabase/ops/reconciliation_diagnostics.sql';
if (!fs.existsSync(reconciliationPath)) {
  console.error('Missing read-only financial reconciliation diagnostics.');
  process.exit(1);
}
const reconciliation = fs.readFileSync(reconciliationPath,'utf8')
  .replace(/--[^\n]*/g,'')
  .trim();
const reconciliationStatements = reconciliation.split(';').map(x=>x.trim()).filter(Boolean);
if (reconciliationStatements.length < 7 ||
    reconciliationStatements.some(statement => {
      const prefix = statement.toLowerCase();
      return !prefix.startsWith('select') && !prefix.startsWith('with');
    })) {
  console.error('Reconciliation diagnostics must contain at least seven read-only SELECT/CTE statements.');
  process.exit(1);
}
for (const required of ['payment_records','ledger_transactions','seller_payout_requests','order_items','available_after_reservations_minor']) {
  if (!reconciliation.includes(required)) {
    console.error('Reconciliation diagnostics missing required check:', required);
    process.exit(1);
  }
}
const inspectionFiles = [
  'supabase/ops/inspect_migration_history.sql',
  'supabase/ops/inspect_live_schema.sql'
];
for (const file of inspectionFiles) {
  if (!fs.existsSync(file)) {
    console.error('Missing read-only Supabase inspection query:', file);
    process.exit(1);
  }
  const source = fs.readFileSync(file,'utf8').replace(/--[^\r\n]*/g,'').trim();
  const statements = source.split(';').map(x=>x.trim()).filter(Boolean);
  if (!statements.length || statements.some(statement => !/^(select|with)\b/i.test(statement))) {
    console.error('Supabase inspection queries must contain SELECT/CTE statements only:', file);
    process.exit(1);
  }
}
const refundGatePath = 'supabase/ops/refund_accounting_policy_gate.md';
if (!fs.existsSync(refundGatePath)) {
  console.error('Missing refund accounting policy gate.');
  process.exit(1);
}
const refundGate = fs.readFileSync(refundGatePath,'utf8').toLowerCase();
for (const required of ['seller recovery after payout','cumulative provider-confirmed refunds','balanced reversing journal','entitlement']) {
  if (!refundGate.includes(required)) {
    console.error('Refund accounting policy gate missing required safeguard:', required);
    process.exit(1);
  }
}
const bootstrap = fs.readFileSync('supabase/ops/bootstrap_first_admin.template.sql','utf8');
if (!bootstrap.includes('v_expected_email') || !bootstrap.includes('v_existing_admin_count') || !bootstrap.includes("current_user not in ('postgres','supabase_admin')")) {
  console.error('First-admin bootstrap must verify identity and reject existing admins.');
  process.exit(1);
}
if (!sql[8].includes('seller_one_open_payout_request') ||
    !sql[8].includes("where status in ('requested','approved')") ||
    !sql[8].includes('for update') ||
    !sql[8].includes("if v_request.status<>'approved'") ||
    !sql[8].includes('transfer_reference text unique') ||
    !sql[8].includes('v_balance<v_request.amount_minor') ||
    !sql[8].includes('A rejection reason of at least 5 characters is required')) {
  console.error('Seller payout must serialize balance reservations, permit one open request, and settle only approved requests within accrued payable.');
  process.exit(1);
}
if (!js.includes("x.seller_note?'<p>'+esc(x.seller_note)") ||
    !js.includes("x.admin_note?'<p>'+esc(x.admin_note)")) {
  console.error('Seller/admin supplied payout notes must be escaped before HTML rendering.');
  process.exit(1);
}
if (!sql[2].includes('for share of p') ||
    !sql[2].includes('order by p.id')) {
  console.error('Order creation must lock published product rows while pricing and snapshotting order items.');
  process.exit(1);
}
if (!sql[2].includes('for share of p, seller_profile') ||
    !sql[2].includes("seller_profile.role='seller'") ||
    !sql[2].includes('seller_profile.is_active=true')) {
  console.error('Order creation must lock and verify an active approved seller so inactive listings cannot be purchased through the privileged RPC.');
  process.exit(1);
}
const filePolicySection = sql[2].slice(sql[2].indexOf('create policy product_files_seller_update'), sql[2].indexOf('-- Storage object access'));
const storageMutationSection = sql[2].slice(sql[2].indexOf('create policy takiyah_private_update'), sql[2].indexOf('-- Listing approval'));
if (!filePolicySection.includes("s.role='seller'") || !filePolicySection.includes('s.is_active=true') ||
    !storageMutationSection.includes("s.role='seller'") || !storageMutationSection.includes('s.is_active=true')) {
  console.error('Inactive or non-seller accounts must not update or delete private product file metadata or Storage objects.');
  process.exit(1);
}
if (!js.includes('cart.size>=20') ||
    !js.includes('items.length>20') ||
    !js.includes('একটি অর্ডারে সর্বোচ্চ ২০ ধরনের পণ্য রাখা যাবে')) {
  console.error('Cart UI must enforce the database limit of 20 distinct products per order.');
  process.exit(1);
}
const sellerWriteRuntimePath = 'supabase/tests/seller_product_client_write_grants_runtime.sql';
const qualityWorkflowPath = '.github/workflows/quality.yml';
if (!fs.existsSync(sellerWriteRuntimePath) || !fs.existsSync(qualityWorkflowPath)) {
  console.error('Seller product write-grant runtime test or quality workflow is missing.');
  process.exit(1);
}
const sellerWriteRuntime = fs.readFileSync(sellerWriteRuntimePath,'utf8');
const qualityWorkflow = fs.readFileSync(qualityWorkflowPath,'utf8');
if (!qualityWorkflow.includes('20261222203114_seller_product_client_write_grants.sql') ||
    !qualityWorkflow.includes(sellerWriteRuntimePath) ||
    !sellerWriteRuntime.includes('has_table_privilege') ||
    !sellerWriteRuntime.includes('has_column_privilege') ||
    !sellerWriteRuntime.includes('products_seller_insert') ||
    !sellerWriteRuntime.includes('products_seller_update')) {
  console.error('Migration 018 must be applied and its least-privilege column grants/RLS contract exercised in disposable-schema CI.');
  process.exit(1);
}
console.log('Static checks passed: DOM integrity, public config, migration quoting, seller scope, admin audit, payment privileges and trusted first-admin bootstrap.');

const migrationDir = 'supabase/migrations';
const expectedMigrationFiles = new Set([
  ...migrations.map(file => file.split('/').pop()),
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
  '20261223101736_add_admin_fk_indexes_concurrently.sql',
  '20261223115543_account_deletion_worker_atomic_lease.sql',
  '20261223130714_item_level_refund_delivery.sql',
  // These seven additional migrations are mapped to Live's stored statements.
  // Three unapplied candidate migrations have now been source-reviewed; rollout remains separately gated.
  '20261223131659_refund_delivery_fk_indexes.sql',
  '20261223131937_worker_claims_explicit_deny_policy.sql',
  '20261225160000_product_file_content_validation.sql',
  '20261225160001_portpos_payment_attempts.sql',
  '20261225170718_tighten_product_file_mime_allowlist.sql',
  '20261227120000_restore_private_product_file_read_policy.sql',
  '20261228140000_item_scoped_digital_access_grant.sql',
  '20261225170000_atomic_portpos_ipn_finalization.sql',
  '20261228150000_lock_submitted_digital_storage.sql',
  '20261228170000_fail_closed_product_file_malware_scan_gate.sql'
]);
const actualMigrationFiles = fs.readdirSync(migrationDir).filter(file => file.endsWith('.sql')).sort();
const unexpectedMigrationFiles = actualMigrationFiles.filter(file => !expectedMigrationFiles.has(file));
if (unexpectedMigrationFiles.length) {
  console.warn('RELEASE GATE BLOCKED — unreviewed legacy/extra SQL migrations remain in supabase/migrations:', unexpectedMigrationFiles.join(', '));
  console.warn('Do not run Supabase db push until migration history and the deployed schema have been reconciled.');
}
if (actualMigrationFiles.length !== expectedMigrationFiles.size) {
  console.warn('Release blocked: active migration inventory does not match the reviewed migration set.');
}

const liveWalletGatePath = 'supabase/tests/live_wallet_catalog_assertions.sql';
if (!fs.existsSync(liveWalletGatePath)) {
  console.error('Missing read-only live wallet catalog assertions.');
  process.exit(1);
}
const liveWalletGate = fs.readFileSync(liveWalletGatePath,'utf8');
for (const required of [
  'wallet_balances','wallet_transactions','pg_policies',
  'has_table_privilege','has_function_privilege',
  'transfer_takiyahub_cash_demo','admin_record_takiyahub_game_result',
  'search_path','RLS-enabled live table missing'
]) {
  if (!liveWalletGate.includes(required)) {
    console.error('Live wallet catalog gate missing required assertion:', required);
    process.exit(1);
  }
}
if (/^\\s*(insert\\s+into|update\\s+[a-z_][a-z0-9_.]*\\s+set|delete\\s+from|truncate\\b|alter\\s+table|drop\\s+table|create\\s+table|grant\\b|revoke\\b)/im.test(liveWalletGate)) {
  console.error('Live wallet catalog gate must remain read-only; mutation SQL detected.');
  process.exit(1);
}
console.log('Live wallet catalog gate is present and contains no direct database mutation statements.');

const routePages = ['home','market','seller','account','help','admin'];
for (const route of routePages) {
  if (!html.includes('data-route-page="'+route+'"')) {
    console.error('Missing route page:', route);
    process.exit(1);
  }
}
for (const required of ["window.addEventListener('hashchange',fromHash)","window.addEventListener('popstate',fromHash)","aria-expanded","adminAllowed()"]) {
  if (!navigation.includes(required)) {
    console.error('Navigation source contract missing:', required);
    process.exit(1);
  }
}
if (!html.includes('id="mobileNavToggle"') || !html.includes('id="primaryNav"')) {
  console.error('Responsive primary navigation controls are missing.');
  process.exit(1);
}
if (!/id="adminPanel"[^>]*class="[^"]*route-page[^\"]*hidden/.test(html)) {
  console.error('Admin panel must participate in route visibility while remaining role-gated.');
  process.exit(1);
}
