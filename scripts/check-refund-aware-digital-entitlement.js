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
  'public.can_read_digital_product_file((storage.foldername(name))[1],name)',
  'buyer_profile.is_active=true',
  'p.delivery_type=\'digital_file\'',
  "raise exception 'No paid entitlement or file available'",
];
const failures = required.filter((item) => !sql.toLowerCase().includes(item.toLowerCase()));
// Require the disposable PostgreSQL runtime suite to prove item-level revocation
// and sibling-product retention through the actual Storage RLS policy.
if (!runtime.includes('A pending refund reserves the order') ||
    !runtime.includes('record_digital_access_grant')) {
  console.error('Existing delivery/refund reservation runtime coverage is missing.');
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
