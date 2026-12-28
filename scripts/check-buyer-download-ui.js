'use strict';
const fs = require('node:fs');
const app = fs.readFileSync('app.js','utf8');
const handler = fs.readFileSync('supabase/functions/download-digital-product/handler.ts','utf8');
const failures = [];
function requireText(source, text, message) {
  if (!source.includes(text)) failures.push(message);
}
requireText(app, "const DIGITAL_FILE_TRANSFER_ENABLED = true;", "Buyer digital download must be enabled in the approved release build.");
requireText(app, "delivery_type_snapshot,unit_price_minor,quantity,line_total_minor", "Customer order query must load immutable delivery type snapshot.");
requireText(app, "i.delivery_type_snapshot==='digital_file'", "Download UI must be restricted to digital-file order items.");
requireText(app, "['paid','processing','completed'].includes(x.status)", "Download UI must require an eligible paid order state.");
requireText(app, "data-download-product=", "Eligible digital order items must expose the guarded download action when enabled.");
requireText(app, "disabled aria-disabled=\"true\">ডাউনলোড সাময়িকভাবে বন্ধ", "Download action must remain visibly disabled before release approval.");
requireText(app, "db.functions.invoke('download-digital-product',{body:{product_id:productId}})", "Frontend must invoke the buyer download Edge Function with product_id.");
requireText(app, "data.access_grant_recorded!==true", "Frontend must reject a response without a recorded access grant.");
requireText(handler, "access_grant_recorded: true", "Edge Function must explicitly attest a committed access grant.");
requireText(handler, "expires_in_seconds: URL_TTL_SECONDS", "Edge Function must return the bounded URL expiry.");
if (failures.length) { console.error(failures.join('\n')); process.exit(1); }
console.log('Buyer digital download UI contract passed; approved release flag is enabled and fail-closed fallback remains present.');
