const fs = require('node:fs');
const path = 'supabase/ops/drafts/refund_aware_digital_entitlement_2026-12-22.sql';
const sql = fs.readFileSync(path, 'utf8');
const runtime = fs.readFileSync('supabase/tests/delivery_evidence_eligibility_runtime.sql', 'utf8');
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
  'Reserve only the first digital item',
  'A refund on one item blocked the non-refunded sibling digital item',
  'record_digital_access_grant',
  "values('two_digital',public.create_order(",
  "set status='completed',",
  "completed_by='22000000-0000-0000-0000-000000000002'",
  'storage_before_refund',
  'storage_after_refund',
  'Settled-refunded digital item remains readable through Storage RLS',
  'Non-refunded sibling digital item lost Storage access',
  'Refund-aware predicate still grants refunded item',
];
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
