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
const normalized = entitlement.replace(/\\s+/g, ' ').toLowerCase();
const storageNormalized = storage.replace(/\\s+/g, ' ').toLowerCase();
const itemScopedRefundChecks = normalized.match(/rl\\.order_item_id = oi\\.id/g) || [];
const fullRefundOnlyChecks = normalized.match(/rr\\.status = 'completed'/g) || [];

if (!/const\\s+DIGITAL_FILE_TRANSFER_ENABLED\\s*=\\s*false\\s*;/.test(app)) {
  failures.push('digital transfer must remain disabled until database and browser release gates pass');
}
if (!normalized.includes("pr.status in ('verified','partially_refunded')")) {
  failures.push('entitlement must recognize verified and partially_refunded payments');
}
if (itemScopedRefundChecks.length < 2 || fullRefundOnlyChecks.length < 2 ||
    !normalized.includes('having sum(rl.gross_refund_minor) >= oi.line_total_minor')) {
  failures.push('both Storage helper and download RPC must revoke only the specifically fully-refunded order item');
}
if (!normalized.includes("o.status in ('paid','processing','completed')") ||
    !normalized.includes("p.delivery_type = 'digital_file'") ||
    !normalized.includes("p.status = 'published'") ||
    !normalized.includes("seller_profile.is_active = true")) {
  failures.push('entitlement must revalidate paid order, digital listing, publication and active seller state');
}
if (!normalized.includes("f.object_path like p_product_id::text || '/deliverables/%'")) {
  failures.push('download metadata must be limited to the dedicated deliverables folder');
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
