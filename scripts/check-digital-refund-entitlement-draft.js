const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const entitlement = fs.readFileSync(
  'supabase/drafts/20261221_line_aware_digital_entitlement_refunds.sql',
  'utf8'
);
const storage = fs.readFileSync(
  'supabase/drafts/20261221_digital_deliverables_storage_boundary.sql',
  'utf8'
);
const failures = [];
const normalized = entitlement.replace(/\s+/g, ' ').toLowerCase();
const storageNormalized = storage.replace(/\s+/g, ' ').toLowerCase();

function functionBody(name) {
  const start = normalized.indexOf('create or replace function public.' + name + '(');
  if (start < 0) return '';
  const end = normalized.indexOf('$function$;', start);
  return end < 0 ? '' : normalized.slice(start, end);
}
const storageHelper = functionBody('can_read_digital_product_file');
const downloadRpc = functionBody('get_entitled_product_file');

for (const [name, body] of [
  ['can_read_digital_product_file', storageHelper],
  ['get_entitled_product_file', downloadRpc]
]) {
  if (!body) {
    failures.push(name + ' definition is missing or incomplete');
    continue;
  }
  if (!body.includes("pr.status in ('verified','partially_refunded')")) {
    failures.push(name + ' must retain access while payment is partially refunded');
  }
  if (!body.includes('rl.order_item_id = oi.id') ||
      !body.includes("rr.status = 'completed'") ||
      !body.includes('having sum(rl.gross_refund_minor) >= oi.line_total_minor')) {
    failures.push(name + ' must revoke only the specific order item after its completed full-line refund');
  }
  if (!body.includes("o.status in ('paid','processing','completed')") ||
      !body.includes("p.delivery_type = 'digital_file'") ||
      !body.includes("p.status = 'published'") ||
      !body.includes('seller_profile.is_active = true')) {
    failures.push(name + ' must revalidate paid order, digital listing, publication and active seller state');
  }
}
if (!/const\s+DIGITAL_FILE_TRANSFER_ENABLED\s*=\s*false\s*;/.test(app)) {
  failures.push('digital transfer must remain disabled until database and browser release gates pass');
}
if (!downloadRpc.includes('oi.product_id = p_product_id') ||
    !downloadRpc.includes("f.object_path like p_product_id::text || '/deliverables/%'")) {
  failures.push('download RPC must return only deliverables for the purchased product');
}
if (!storageNormalized.includes("(storage.foldername(name))[2] = 'deliverables'") ||
    !storageNormalized.includes('public.can_read_digital_product_file((storage.foldername(name))[1])')) {
  failures.push('customer Storage reads must be restricted to deliverables and the line-aware entitlement helper');
}
if (!entitlement.includes('Two order_items for the same product') ||
    !entitlement.includes('at least one') ||
    !entitlement.includes('quantity > 1') ||
    !entitlement.includes('all-or-none entitlement')) {
  failures.push('same-product multiple-line behavior and quantity limitation must remain documented');
}
if (!entitlement.includes('Partial monetary refunds below the original line total do not revoke access')) {
  failures.push('partial-refund download policy must remain explicit for owner review');
}

if (failures.length) {
  console.error('Digital refund entitlement draft contract failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Digital refund entitlement draft contract passed (source-level only; PostgreSQL runtime behavior is not tested here).');
