const fs = require('node:fs');
const html = fs.readFileSync('index.html','utf8');
const js = fs.readFileSync('app.js','utf8');
const htmlIds = new Set([...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]));
const usedIds = new Set([...js.matchAll(/\$\('([^']+)'\)/g)].map(m=>m[1]));
const missing = [...usedIds].filter(id=>!htmlIds.has(id));
if (missing.length) {
  console.error('Missing DOM IDs referenced by app.js:', missing.join(', '));
  process.exit(1);
}
if (!html.includes('./config.js') || !html.includes('./app.js')) {
  console.error('Frontend script references are missing.');
  process.exit(1);
}
if (/service_role\s*[:=]/i.test(fs.readFileSync('config.js','utf8'))) {
  console.error('A service_role reference must never be placed in browser configuration.');
  process.exit(1);
}
for (const file of [
  'supabase/migrations/20261220000100_core_marketplace.sql',
  'supabase/migrations/20261220000200_security_hardening.sql',
  'supabase/migrations/20261220000300_orders_delivery_ledger.sql',
  'supabase/migrations/20261220000400_admin_order_operations.sql',
  'supabase/migrations/20261220000500_seller_order_view.sql'
]) {
  const migration = fs.readFileSync(file,'utf8');
  const dollarQuotes = (migration.match(/\$\$/g) || []).length;
  if (dollarQuotes % 2 !== 0) {
    console.error('Unbalanced SQL dollar quotes:', file);
    process.exit(1);
  }
}
for (const required of ['get_seller_order_items','admin_advance_order','PASSWORD_RECOVERY']) {
  if (!js.includes(required)) {
    console.error('Missing frontend integration:', required);
    process.exit(1);
  }
}
console.log('Static checks passed: DOM references, public config, SQL quoting and key integrations.');
