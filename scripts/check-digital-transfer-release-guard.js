const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const failures = [];

if (!/const\s+DIGITAL_FILE_TRANSFER_ENABLED\s*=\s*false\s*;/.test(app)) {
  failures.push('buyer digital file transfer must remain explicitly disabled');
}
const cartCheckout = app.slice(app.indexOf('async function checkoutCart('), app.indexOf('function renderCatalog(', app.indexOf('async function checkoutCart(')));
const directCheckout = app.slice(app.indexOf('async function placeOrder('), app.indexOf('let catalogProducts=', app.indexOf('async function placeOrder(')));
if (!/portposCheckoutEnabled:\s*false/.test(config) ||
    !cartCheckout.includes('if(cfg.portposCheckoutEnabled!==true)') ||
    cartCheckout.indexOf('if(cfg.portposCheckoutEnabled!==true)') > cartCheckout.indexOf("db.rpc('create_order'") ||
    !directCheckout.includes('if(cfg.portposCheckoutEnabled!==true)') ||
    directCheckout.indexOf('if(cfg.portposCheckoutEnabled!==true)') > directCheckout.indexOf("db.rpc('create_order'")) {
  failures.push('all customer order creation paths must fail closed before create_order until PortPos is configured');
}
if (!/const\s+DIGITAL_FILE_UPLOAD_ENABLED\s*=\s*cfg\.digitalFileUploadEnabled\s*===\s*true\s*;/.test(app) || !/digitalFileUploadEnabled:\s*false/.test(config)) {
  failures.push('seller upload must require an explicit boolean deployment opt-in');
}
const uploadDisabledByDefault = ({}).digitalFileUploadEnabled === true;
const uploadEnabledExplicitly = ({ digitalFileUploadEnabled: true }).digitalFileUploadEnabled === true;
const uploadRejectsStringFlag = ({ digitalFileUploadEnabled: 'true' }).digitalFileUploadEnabled === true;
if (uploadDisabledByDefault || !uploadEnabledExplicitly || uploadRejectsStringFlag) {
  failures.push('seller upload must default off and accept only an explicit boolean true');
}
function functionBody(name, nextName) {
  const start = app.indexOf('async function ' + name + '(');
  const end = app.indexOf('async function ' + nextName + '(', start + 1);
  return start < 0 || end < 0 ? '' : app.slice(start, end);
}
const upload = functionBody('uploadProductFile', 'downloadProductFile');
if (!app.includes('const productFileUploadsInFlight=new Set();') ||
    !upload.includes('productFileUploadsInFlight.has(productId)') ||
    !upload.includes('productFileUploadsInFlight.add(productId)') ||
    !upload.includes('productFileUploadsInFlight.delete(productId)') ||
    !/finally\s*\{[\s\S]*?productFileUploadsInFlight\.delete\(productId\)/.test(upload)) {
  failures.push('same-product seller uploads must be serialized and the in-flight lock must always be released');
}
const download = functionBody('downloadProductFile', 'placeOrder');
if (!upload.includes('if(!DIGITAL_FILE_UPLOAD_ENABLED)') ||
    upload.indexOf('if(!DIGITAL_FILE_UPLOAD_ENABLED)') > upload.indexOf('db.storage.from')) {
  failures.push('seller upload handler must check its dedicated upload flag before Storage access');
}
if (!upload.includes("db.functions.invoke('validate-product-file',{body:{product_id:productId}})") ||
    upload.indexOf("db.functions.invoke('validate-product-file'") > upload.indexOf("update({status:'pending_review',rejection_note:null})")) {
  failures.push('seller upload must pass trusted byte validation before review submission');
}
if (!download.includes('if(!DIGITAL_FILE_TRANSFER_ENABLED)') ||
    download.indexOf('if(!DIGITAL_FILE_TRANSFER_ENABLED)') > download.indexOf("db.functions.invoke('download-digital-product'")) ||
    !download.includes("db.functions.invoke('download-digital-product',{body:{product_id:productId}})") ||
    download.includes("db.rpc('get_entitled_product_file'") ||
    download.includes('db.storage.from(')) {
  failures.push('buyer downloads must remain disabled and, when separately released, use only the trusted download Edge Function rather than direct browser RPC/Storage signing');
}
if (!/option\s+value=["']digital_file["'][^>]*>/.test(html) || !html.includes('id="productFile"')) {
  failures.push('seller form must provide a draft-only digital product upload field');
}
if (!(html + app).includes('ডিজিটাল পণ্য প্রথমে Draft হবে') ||
    !(html + app).includes('ডিজিটাল ফাইল ডাউনলোড সাময়িকভাবে বন্ধ')) {
  failures.push('UI must explain draft validation and disabled buyer downloads');
}
if (/createSignedUrl\(/.test(upload)) failures.push('upload handler must not create signed download URLs');

if (failures.length) {
  console.error('Digital transfer release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Digital transfer release guard passed: seller upload is opt-in and defaults off; buyer downloads remain disabled.');
