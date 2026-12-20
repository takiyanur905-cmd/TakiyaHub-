const fs = require('node:fs');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const failures = [];

if (!/const\s+DIGITAL_FILE_TRANSFER_ENABLED\s*=\s*false\s*;/.test(app)) {
  failures.push('digital file transfer must remain explicitly disabled');
}
function functionBody(name, nextName) {
  const start = app.indexOf('async function ' + name + '(');
  const end = app.indexOf('async function ' + nextName + '(', start + 1);
  return start < 0 || end < 0 ? '' : app.slice(start, end);
}
const upload = functionBody('uploadProductFile', 'downloadProductFile');
const download = functionBody('downloadProductFile', 'placeOrder');
if (!upload.includes('if(!DIGITAL_FILE_TRANSFER_ENABLED)') ||
    upload.indexOf('if(!DIGITAL_FILE_TRANSFER_ENABLED)') > upload.indexOf('db.storage.from')) {
  failures.push('upload handler must fail closed before reading or uploading a file');
}
if (!download.includes('if(!DIGITAL_FILE_TRANSFER_ENABLED)') ||
    download.indexOf('if(!DIGITAL_FILE_TRANSFER_ENABLED)') > download.indexOf("db.rpc('get_entitled_product_file'")) {
  failures.push('download handler must fail closed before entitlement or signed-URL requests');
}
if (!/option\s+value=["']digital_file["'][^>]*disabled/i.test(html)) {
  failures.push('digital-file product type must remain unavailable in the seller form');
}
if (!(html + app).includes('ডিজিটাল ফাইল আপলোড বর্তমানে বন্ধ') ||
    !(html + app).includes('ডিজিটাল ফাইল ডাউনলোড সাময়িকভাবে বন্ধ')) {
  failures.push('buyer and seller UI must explain that digital transfer is disabled');
}
if (/createSignedUrl\(/.test(upload)) failures.push('upload handler must not create signed download URLs');

if (failures.length) {
  console.error('Digital transfer release guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Digital transfer release guard passed: upload/download fail closed before Storage or entitlement operations.');
