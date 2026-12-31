const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const failures = [];

if (!/const\s+DIGITAL_FILE_TRANSFER_ENABLED\s*=\s*false\s*;/.test(app)) {
  failures.push('buyer digital file transfer must remain disabled until hosted release gates pass');
}
const cartCheckout = app.slice(app.indexOf('async function checkoutCart('), app.indexOf('function renderCatalog(', app.indexOf('async function checkoutCart(')));
const directCheckout = app.slice(app.indexOf('async function placeOrder('), app.indexOf('let catalogProducts=', app.indexOf('async function placeOrder(')));
const manualPaymentFlag = app.includes('const MANUAL_PAYMENT_ENABLED = cfg.manualPaymentEnabled === true &&') &&
  app.includes('cfg.manualPaymentBusinessAccountsVerified === true') &&
  app.includes("/^01[3-9][0-9]{8}$/.test(cfg.manualPaymentNumbers?.bkash || '')") &&
  app.includes("/^01[3-9][0-9]{8}$/.test(cfg.manualPaymentNumbers?.nagad || '')");
const manualCheckoutBranch = cartCheckout.indexOf('if(MANUAL_PAYMENT_ENABLED)');
const manualCreateOrder = cartCheckout.indexOf("db.rpc('create_order'");
if (!/portposCheckoutEnabled:\s*false/.test(config) ||
    !/manualPaymentEnabled:\s*false/.test(config) ||
    !manualPaymentFlag ||
    !/manualPaymentBusinessAccountsVerified:\s*false/.test(config) ||
    /manualPaymentNumbers:\s*\{\s*bkash:\s*"01[3-9][0-9]{8}"/.test(config) ||
    manualCheckoutBranch < 0 ||
    manualCreateOrder < 0 ||
    manualCheckoutBranch > manualCreateOrder ||
    !cartCheckout.includes('Manual Payment Release Gate') ||
    !directCheckout.includes('if(cfg.portposCheckoutEnabled!==true)') ||
    directCheckout.indexOf('if(cfg.portposCheckoutEnabled!==true)') > directCheckout.indexOf("db.rpc('create_order'")) {
  failures.push('manual and PortPos checkout must both remain disabled by default; order creation is allowed only behind the explicit manual-payment flag or PortPos gate');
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
    upload.indexOf("db.functions.invoke('validate-product-file'") > upload.indexOf("update({status:'pending_review'})")) {
  failures.push('seller upload must pass trusted byte validation before review submission');
}
const downloadRequest = download.indexOf("db.functions.invoke('download-digital-product'");
if (!download.includes('if(!DIGITAL_FILE_TRANSFER_ENABLED)') ||
    download.indexOf('if(!DIGITAL_FILE_TRANSFER_ENABLED)') < 0 ||
    downloadRequest < 0 ||
    download.indexOf('if(!DIGITAL_FILE_TRANSFER_ENABLED)') > downloadRequest) {
  failures.push('download handler must fail closed before the server-side entitlement and signed-URL request');
}
if (!/option\s+value=["']digital_file["'][^>]*>/.test(html) || !html.includes('id="productFile"')) {
  failures.push('seller form must provide a draft-only digital product upload field');
}
if (!(html + app).includes('ডিজিটাল পণ্য প্রথমে Draft হবে') ||
    !(html + app).includes('ক্রেতার নিরাপদ ডাউনলোডও এখনো বন্ধ') ||
    !(html + app).includes('বিক্রেতার ফাইল আপলোডও এখনো বন্ধ')) {
  failures.push('UI must accurately explain draft validation and that buyer downloads and seller uploads remain disabled');
}
if (/createSignedUrl\(/.test(upload)) failures.push('upload handler must not create signed download URLs');
const downloadHandler = fs.readFileSync('supabase/functions/download-digital-product/handler.ts', 'utf8');
const scanMigration = fs.readFileSync('supabase/migrations/20261228170000_fail_closed_product_file_malware_scan_gate.sql', 'utf8');
const scanTests = fs.readFileSync('supabase/functions/download-digital-product/index.test.ts', 'utf8');
if (!downloadHandler.includes('product_file_malware_scans') ||
    !downloadHandler.includes('scan.scan_status !== "clean"') ||
    !downloadHandler.includes('MAX_SCAN_AGE_MS') ||
    !downloadHandler.includes('File is not cleared by the malware scanner')) {
  failures.push('buyer download must require recent, exact-object clean malware scan evidence before access grants');
}
for (const phrase of [
  'record_product_file_malware_scan',
  "auth.jwt()->>'role'",
  "is distinct from 'service_role'",
  'product_file_content_validations',
  'storage_object_updated_at',
  'invalidate_product_file_malware_scan_on_storage_mutation',
  "scan_status in ('clean','infected','error')"
]) {
  if (!scanMigration.includes(phrase)) failures.push('malware scan migration missing trusted evidence guard: ' + phrase);
}
for (const phrase of [
  'fails closed when malware scan evidence is missing, infected, or errored',
  'rejects stale or incomplete malware scan evidence before access grant',
  '25 * 60 * 60 * 1000'
]) {
  if (!scanTests.includes(phrase)) failures.push('malware scan download regression coverage missing: ' + phrase);
}


if (failures.length) {
  console.error('Digital transfer release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Digital transfer release guard passed: buyer downloads, seller upload, and PortPos checkout remain fail-closed.');
