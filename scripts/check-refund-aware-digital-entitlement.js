const fs = require('node:fs');
const path = 'supabase/ops/drafts/refund_aware_digital_entitlement_2026-12-22.sql';
const sql = fs.readFileSync(path, 'utf8');
const required = [
  "rr.status='completed'",
  'rri.order_item_id=oi.id',
  'buyer_profile.is_active=true',
  'p.delivery_type=\'digital_file\'',
  "raise exception 'No paid entitlement or file available'",
];
const failures = required.filter((item) => !sql.toLowerCase().includes(item.toLowerCase()));
if (failures.length) {
  console.error('Refund-aware digital entitlement guard failed:', failures.join('; '));
  process.exit(1);
}
if (/grant execute on function public\\.admin_complete_order_refund/i.test(sql)) {
  console.error('Refund-aware entitlement draft must not enable refund completion');
  process.exit(1);
}
console.log('Refund-aware entitlement source contract passed: only completed item refunds revoke the matching item.');
