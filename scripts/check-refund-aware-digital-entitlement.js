const fs = require('node:fs');
const path = 'supabase/ops/drafts/refund_aware_digital_entitlement_2026-12-22.sql';
const sql = fs.readFileSync(path, 'utf8');
const runtime = fs.readFileSync('supabase/tests/delivery_evidence_eligibility_runtime.sql', 'utf8');
const storagePolicyMigration = fs.readFileSync('supabase/migrations/20261227120000_restore_private_product_file_read_policy.sql', 'utf8');
const storagePolicyRequired = [
  'revoke all on function public.can_read_digital_product_file(text)',
  'from public, anon, authenticated, service_role',
  'create policy takiyah_private_read on storage.objects',
  'and p.seller_id = (select auth.uid())',
  'or public.is_admin()',
  'Buyer downloads must use the Edge Function',
];
const storagePolicyFailures = storagePolicyRequired.filter((item) => !storagePolicyMigration.includes(item));
if (storagePolicyFailures.length || /can_read_digital_product_file\\(\\(storage\\.foldername\\(name\\)\\)\\[1\\]\\)/.test(storagePolicyMigration)) {
  console.error('Private Storage read policy must keep buyer access behind the entitlement-checked download Edge Function:', storagePolicyFailures.join('; '));
  process.exit(1);
}
const required = [
  "rr.status='completed'",
  'rri.order_item_id=oi.id',
  'f.object_path=p_object_name',
  'can_read_digital_product_file(p_product_folder text,p_object_name text)',
  'CREATE POLICY takiyah_private_read ON storage.objects',
  'CREATE POLICY takiyah_private_seller_upload ON storage.objects',
  'CREATE POLICY takiyah_private_seller_delete ON storage.objects',
  "buyer_profile.role='customer'",
  'public.can_read_digital_product_file((storage.foldername(name))[1],name)',
  'buyer_profile.is_active=true',
  'p.delivery_type=\'digital_file\'',
  "raise exception 'No paid entitlement or file available'",
];
const failures = required.filter((item) => !sql.toLowerCase().includes(item.toLowerCase()));
// Require the disposable PostgreSQL runtime suite to prove item-level revocation
// and sibling-product retention through the actual Storage RLS policy.
const runtimeRequired = [
  'A pending refund reserves the order',
  'record_digital_access_grant',
  "values('two_digital',public.create_order(",
  "admin_review_order_refund(v_refund,'approved'",
  'admin_complete_order_refund(',
  'CI-DIGITAL-REFUND-PROVIDER-0001',
  "review_class from public.refund_requests where id=v_refund)<>'exception_review'",
  'ledger_transaction_is_balanced(v_refund_tx)',
  'storage_before_refund',
  'storage_after_refund',
  'Settled-refunded digital item remains readable through Storage RLS',
  'Non-refunded sibling digital item lost Storage access',
  'Refund-aware predicate still grants refunded item',
];
if (/update public\.refund_requests[\s\S]{0,250}set status='completed'/i.test(runtime)) {
  console.error('Runtime coverage must use the maker-checker completion RPC, not direct refund status mutation.');
  process.exit(1);
}
const runtimeFailures = runtimeRequired.filter((item) => !runtime.includes(item));
if (runtimeFailures.length) {
  console.error('Settled-refund Storage RLS runtime coverage is incomplete:', runtimeFailures.join('; '));
  process.exit(1);
}
if (failures.length) {
  console.error('Refund-aware digital entitlement guard failed:', failures.join('; '));
  process.exit(1);
}
if (/grant execute on function public\.admin_complete_order_refund/i.test(sql)) {
  console.error('Refund-aware entitlement draft must not enable refund completion');
  process.exit(1);
}
console.log('Refund-aware entitlement source contract and settled-refund Storage RLS runtime coverage are present. Hosted Storage API/signature validation remains separate.');
