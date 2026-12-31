'use strict';

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '..');
const mime = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8' };
const server = http.createServer((req, res) => {
  const pathname = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname);
  const file = path.resolve(root, '.' + pathname);
  if (!file.startsWith(root + path.sep) && file !== root) { res.writeHead(403).end(); return; }
  fs.readFile(file, (err, body) => {
    if (err) { res.writeHead(404).end('not found'); return; }
    res.writeHead(200, { 'content-type': mime[path.extname(file)] || 'application/octet-stream', 'cache-control': 'no-store' });
    res.end(body);
  });
});

const supabaseStub = `
window.__takiyaAuthCalls = [];
window.__takiyaDbCalls = [];
window.__takiyaSession = window.__takiyaSession || null;
window.__takiyaSellerMode = window.__takiyaSellerMode === true;
window.supabase = { createClient: () => {
  const query = (table) => {
    const q = { updateValue:null, insertValue:null, select(){return q}, eq(column,value){q.filters=q.filters||[];q.filters.push([column,value]);return q}, neq(){return q}, in(){return q}, order(){return q}, range(){return q}, limit(){return q}, insert(value){q.insertValue=value;window.__takiyaDbCalls.push(['insert',table,value]);return q}, upsert(value){window.__takiyaDbCalls.push(['upsert',table,value]);return q}, update(value){q.updateValue=value;window.__takiyaDbCalls.push(['update',table,value]);return q}, delete(){window.__takiyaDbCalls.push(['delete',table]);return q}, maybeSingle(){const productId=q.filters?.find(([column])=>column==='product_id')?.[1];const insertedId='smoke-product-'+window.__takiyaDbCalls.filter(call=>call[0]==='insert'&&call[1]==='products').length;const data=table==='profiles'?{display_name:window.__takiyaSellerMode?'Smoke Seller':'Smoke Customer',phone:null,role:window.__takiyaSellerMode?'seller':'customer',is_active:true}:table==='product_files'&&window.__takiyaPreviousFileEnabled&&productId?{product_id:productId,object_path:productId+'/old-file.txt',original_name:'old-file.txt',mime_type:'text/plain',byte_size:8,uploaded_by:'smoke-seller',bucket_id:'takiya-product-files'}:table==='products'&&q.insertValue?{id:insertedId,status:q.insertValue.status}:table==='products'&&q.updateValue?.status==='pending_review'?{id:'smoke-product',status:'pending_review'}:null;return Promise.resolve({data,error:null})}, then(resolve,reject){const last=window.__takiyaDbCalls[window.__takiyaDbCalls.length-1];const result=window.__takiyaMetadataFail&&last?.[0]==='upsert'&&last?.[1]==='product_files'?{data:null,error:{message:'metadata write rejected'}}:{data:[],error:null};return Promise.resolve(result).then(resolve,reject)} };
    return q;
  };
  return {
    auth: {
      async getSession(){return {data:{session:window.__takiyaSession},error:null}},
      onAuthStateChange(callback){window.__takiyaAuthCallback=callback;return {data:{subscription:{unsubscribe(){}}}}},
      async signUp(args){window.__takiyaAuthCalls.push(['signUp',args.email]);return {data:{user:null,session:null},error:null}},
      async signInWithPassword(args){window.__takiyaAuthCalls.push(['signInWithPassword',args.email]);const user={id:'smoke-user',email:args.email,email_confirmed_at:null};window.__takiyaSession={user};return {data:{user,session:window.__takiyaSession},error:null}},
      async resetPasswordForEmail(email,options){window.__takiyaAuthCalls.push(['resetPasswordForEmail',email,options?.redirectTo]);return {data:{},error:null}},
      async resend(args){window.__takiyaAuthCalls.push(['resend',args.type,args.email]);return {data:{},error:null}},
      async updateUser(args){window.__takiyaAuthCalls.push(['updateUser',args.password||null,args.email||null]);return {data:{},error:null}},
      async signOut(){window.__takiyaAuthCalls.push(['signOut']);window.__takiyaSession=null;return {error:null}}
    },
    from(table){return query(table)},
    rpc:async(name,args)=>{window.__takiyaDbCalls.push(['rpc',name,args]);return {data:null,error:null}},
    functions:{invoke:async(name,args)=>{window.__takiyaDbCalls.push(['function',name,args]);return window.__takiyaValidationFail?{data:{validated:false},error:null}:{data:{validated:true},error:null}}},
    storage:{from(bucket){return {upload:async(path,file,options)=>{window.__takiyaDbCalls.push(['storage.upload',bucket,path,file?.name,options]);return {data:null,error:null}},createSignedUrl:async()=>({data:{signedUrl:'#'},error:null}),remove:async(paths)=>{window.__takiyaDbCalls.push(['storage.remove',bucket,paths]);if(window.__takiyaStorageRemoveThrows)throw new Error('storage cleanup network failure');return window.__takiyaStorageRemoveFail?{data:null,error:{message:'storage cleanup rejected'}}:{data:[],error:null}}}}}
  };
}};
`;

async function main() {
  await new Promise(resolve => server.listen(4173, '127.0.0.1', resolve));
  const browser = await chromium.launch({ headless: true });
  const failures = [];
  try {
    for (const viewport of [{name:'desktop',width:1365,height:900},{name:'mobile',width:390,height:844}]) {
      const page = await browser.newPage({ viewport: { width: viewport.width, height: viewport.height } });
      page.on('pageerror', error => failures.push(viewport.name + ' uncaught page error: ' + error.message));
      page.on('console', msg => { if (msg.type() === 'error') failures.push(viewport.name + ' console error: ' + msg.text()); });
      await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route => route.fulfill({status:200,contentType:'application/javascript',body:supabaseStub}));
      await page.goto('http://127.0.0.1:4173/index.html?payment=return&order=81000000-0000-0000-0000-000000000001', { waitUntil: 'networkidle' });
      await page.locator('#paymentReturnNotice').waitFor({state:'attached'});
      if (!(await page.locator('#paymentReturnNotice').textContent()).includes('Redirect পেমেন্ট নিশ্চিত করে না')) failures.push(viewport.name + ' payment-return safety notice text was not prepared');
      if (await page.locator('#paymentReturnNotice').isVisible()) failures.push(viewport.name + ' payment-return notice should remain hidden on the login-only entry screen');
      if ((await page.evaluate(() => window.location.search)).includes('payment=return')) failures.push(viewport.name + ' payment-return query was not cleared after showing the safe notice');
      await page.locator('#authPanel').waitFor({state:'visible'});
      if (await page.locator('header').isVisible()) failures.push(viewport.name + ' site header should stay hidden on the login-only entry screen');
      await page.locator('#market').waitFor({state:'hidden'});
      if (await page.locator('#primaryNav').isVisible()) failures.push(viewport.name + ' navigation was visible before login');
      if (await page.locator('#loginCta').isVisible()) failures.push(viewport.name + ' duplicate login CTA was visible on login screen');
      if (await page.locator('#signupBtn').count()) failures.push(viewport.name + ' signup control must not appear on the login-only entry page');
      if (await page.locator('#resetBtn').isVisible() !== true) failures.push(viewport.name + ' password-reset action should be available on the login screen');
      await page.locator('#authEmail').fill('browser-smoke@example.invalid');
      await page.locator('#resetBtn').click();
      await page.waitForFunction(() => window.__takiyaAuthCalls.some(call => call[0] === 'resetPasswordForEmail'));
      const resetCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!resetCalls.some(call => call[0] === 'resetPasswordForEmail' && call[1] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' password-reset action did not call Auth resetPasswordForEmail');
      await page.locator('#authPassword').fill('SmokeTestPassword123!');
      await page.locator('#togglePassword').click();
      if (await page.locator('#authPassword').getAttribute('type') !== 'text') failures.push(viewport.name + ' password show control did not reveal the password');
      await page.locator('#togglePassword').click();
      if (await page.locator('#authPassword').getAttribute('type') !== 'password') failures.push(viewport.name + ' password hide control did not mask the password');
      await page.locator('#authPassword').press('Enter');
      await page.locator('#logoutBtn').waitFor({state:'visible'});
      await page.waitForTimeout(250);
      const authNavState = await page.evaluate(() => ({
        bodyClass: document.body.className,
        authFlag: window.__takiyaHubAuthenticated,
        navCallbackType: typeof window.__takiyaHubAuthState,
        navClass: document.querySelector('#primaryNav')?.className,
        loginCalls: window.__takiyaAuthCalls,
        authMessage: document.querySelector('#authMsg')?.textContent
      }));
      const navigationReady = viewport.name === 'mobile'
        ? await page.locator('#mobileNavToggle').isVisible()
        : await page.locator('#primaryNav').isVisible();
      if (!authNavState.bodyClass.includes('is-authenticated') || !navigationReady) {
        failures.push(viewport.name + ' navigation did not unlock after login: ' + JSON.stringify(authNavState));
        await page.close();
        continue;
      }
      if (!(await page.locator('body').evaluate(el=>el.classList.contains('is-authenticated')))) failures.push(viewport.name + ' authenticated body state was not applied');
      const loginCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!loginCalls.some(call => call[0] === 'signInWithPassword' && call[1] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' login button did not call Auth signInWithPassword');
      if (viewport.name === 'mobile') {
        await page.locator('#mobileNavToggle').click();
        if (await page.locator('#primaryNav').isVisible() !== true) failures.push('mobile navigation toggle did not open the menu after login');
      }
      for (const route of ['home','market','cart','orders','seller','seller-earnings','account','profile','refunds','help']) {
        const link=page.locator('#primaryNav a[href="#'+route+'"]');
        if (await link.count() !== 1) failures.push(viewport.name + ' missing separate top navigation item: '+route);
        if (viewport.name === 'mobile' && route !== 'home') await page.locator('#mobileNavToggle').click();
        await link.click();
        if (await page.locator('#'+route).isVisible() !== true) failures.push(viewport.name + ' separate page route did not become visible: '+route);
        if (route === 'market') await page.getByText('প্রকাশিত ডিজিটাল পণ্য ও সেবা').waitFor();
      }
      if (await page.locator('#customerRefundPanel').count() !== 1) failures.push(viewport.name + ' customer refund panel is missing');
      if (await page.locator('#adminRefundQueue').count() !== 1) failures.push(viewport.name + ' admin refund queue is missing');
      await page.locator('#logoutBtn').click();
      await page.locator('#authPanel').waitFor({state:'visible'});
      await page.locator('#logoutBtn').waitFor({state:'hidden'});
      if (await page.locator('#primaryNav').isVisible()) failures.push(viewport.name + ' navigation remained visible after logout');
      if (await page.locator('#market').isVisible()) failures.push(viewport.name + ' protected pages remained visible after logout');
      const logoutCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!logoutCalls.some(call => call[0] === 'signOut')) failures.push(viewport.name + ' logout did not call Auth signOut');
      await page.evaluate(() => window.__takiyaAuthCallback?.('PASSWORD_RECOVERY', { user: { id: 'smoke-user' } }));
      await page.locator('#recoveryPanel').waitFor({state:'visible'});
      await page.locator('#newPassword').fill('NewSmokePassword123!');
      await page.locator('#saveNewPasswordBtn').click();
      await page.locator('#recoveryPanel').waitFor({state:'hidden'});
      // Exercise the seller UI in a fresh browser page with a pre-authenticated mock seller.
      // Keeping this fixture isolated avoids races with the customer password-recovery lifecycle above.
      const sellerPage = await browser.newPage({ viewport: { width: viewport.width, height: viewport.height } });
      sellerPage.on('pageerror', error => failures.push(viewport.name + ' seller page error: ' + error.message));
      sellerPage.on('console', msg => { if (msg.type() === 'error') failures.push(viewport.name + ' seller console error: ' + msg.text()); });
      await sellerPage.addInitScript(() => {
        window.__takiyaSellerMode = true;
        window.__takiyaSession = {user:{id:'smoke-seller',email:'seller-smoke@example.invalid',email_confirmed_at:'2026-01-01T00:00:00Z'}};
      });
      await sellerPage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route => route.fulfill({status:200,contentType:'application/javascript',body:supabaseStub}));
      await sellerPage.goto('http://127.0.0.1:4173/index.html#seller', { waitUntil: 'networkidle' });
      await sellerPage.locator('#sellerProductPanel').waitFor({state:'attached'});
      await sellerPage.waitForTimeout(1000);
      const sellerState = await sellerPage.evaluate(() => ({
        authenticated: document.body.classList.contains('is-authenticated'),
        hash: location.hash,
        sellerRouteActive: document.querySelector('#seller')?.classList.contains('is-active'),
        profileText: document.querySelector('#profileText')?.textContent || '',
        sellerPanelClass: document.querySelector('#sellerProductPanel')?.className || '',
        sellerPanelVisible: !!document.querySelector('#seller')?.classList.contains('is-active') && !!document.querySelector('#sellerProductPanel') && getComputedStyle(document.querySelector('#sellerProductPanel')).display !== 'none' && !document.querySelector('#sellerProductPanel').classList.contains('hidden')
      }));
      if (!sellerState.sellerPanelVisible) {
        failures.push(viewport.name + ' seller page state did not expose seller controls: ' + JSON.stringify(sellerState));
        await sellerPage.close();
        continue;
      }
      await sellerPage.locator('#productTitle').fill('Seller Upload Gate Test');
      await sellerPage.locator('#productCategory').fill('Templates');
      await sellerPage.locator('#productPrice').fill('10');
      await sellerPage.locator('#productSummary').fill('A sufficiently long seller upload test summary.');
      await sellerPage.locator('#productDescription').fill('A sufficiently detailed description for the seller upload release gate browser test.');
      const digitalOption = sellerPage.locator('#deliveryType option[value="digital_file"]');
      if (!(await digitalOption.evaluate(option => option.disabled))) failures.push(viewport.name + ' disabled digital upload option remained selectable');
      if (!(await sellerPage.locator('#productFile').isDisabled())) failures.push(viewport.name + ' disabled digital upload file input remained enabled');
      await sellerPage.locator('#productFile').setInputFiles({name:'sample.txt',mimeType:'text/plain',buffer:Buffer.from('safe test content')});
      // Force the disabled option only to exercise the server-side fail-closed guard;
      // ordinary users cannot select it through the UI.
      await sellerPage.locator('#deliveryType').evaluate(el => { el.value = 'digital_file'; });
      await sellerPage.locator('#submitProductBtn').click();
      await sellerPage.locator('#productMsg').getByText('ডিজিটাল ফাইল আপলোড এখনো চালু নয়।').waitFor();
      const sellerCalls = await sellerPage.evaluate(() => window.__takiyaDbCalls);
      if (sellerCalls.some(call => call[0] === 'insert' && call[1] === 'products')) failures.push(viewport.name + ' disabled seller upload created a product record');
      if (sellerCalls.some(call => call[0] === 'storage.upload' || call[0] === 'function' && call[1] === 'validate-product-file')) failures.push(viewport.name + ' disabled seller upload touched Storage or validator');
      await sellerPage.close();
      // Exercise the enabled upload path against a deterministic mocked backend.
      const sellerEnabledPage = await browser.newPage({ viewport: { width: viewport.width, height: viewport.height } });
      sellerEnabledPage.on('pageerror', error => failures.push(viewport.name + ' enabled seller page error: ' + error.message));
      await sellerEnabledPage.addInitScript(() => {
        window.__takiyaSellerMode = true;
        window.__takiyaSession = {user:{id:'smoke-seller',email:'seller-smoke@example.invalid',email_confirmed_at:'2026-01-01T00:00:00Z'}};
        window.__takiyaValidationFail = false;
      });
      await sellerEnabledPage.route('http://127.0.0.1:4173/config.js', route => route.fulfill({
        status:200,contentType:'text/javascript',
        body:fs.readFileSync(path.join(root,'config.js'),'utf8').replace('digitalFileUploadEnabled: false','digitalFileUploadEnabled: true')
      }));
      await sellerEnabledPage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route => route.fulfill({status:200,contentType:'application/javascript',body:supabaseStub}));
      await sellerEnabledPage.goto('http://127.0.0.1:4173/index.html#seller', { waitUntil: 'networkidle' });
      await sellerEnabledPage.locator('#sellerProductPanel').waitFor({state:'visible'});
      await sellerEnabledPage.locator('#productTitle').fill('Enabled Seller Upload Test');
      await sellerEnabledPage.locator('#productCategory').fill('Templates');
      await sellerEnabledPage.locator('#productPrice').fill('10');
      await sellerEnabledPage.locator('#productSummary').fill('A sufficiently long seller upload test summary.');
      await sellerEnabledPage.locator('#productDescription').fill('A sufficiently detailed description for the seller upload release gate browser test.');
      await sellerEnabledPage.locator('#deliveryType').selectOption('digital_file');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'enabled-sample.txt',mimeType:'text/plain',buffer:Buffer.from('safe test content')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText('ফাইল প্রাইভেট স্টোরেজে যুক্ত হয়েছে এবং পণ্য Admin পর্যালোচনায় জমা হয়েছে।').waitFor();
      const successCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      const uploadAt = successCalls.findIndex(call => call[0] === 'storage.upload');
      const metadataAt = successCalls.findIndex(call => call[0] === 'upsert' && call[1] === 'product_files');
      const validationAt = successCalls.findIndex(call => call[0] === 'function' && call[1] === 'validate-product-file');
      const reviewAt = successCalls.findIndex(call => call[0] === 'update' && call[1] === 'products' && call[2]?.status === 'pending_review');
      if ([uploadAt,metadataAt,validationAt,reviewAt].some(index => index < 0) || !(uploadAt < metadataAt && metadataAt < validationAt && validationAt < reviewAt)) failures.push(viewport.name + ' enabled seller upload did not follow Storage → metadata → byte validation → pending review order');

      // Buyer transfer stays disabled even when seller draft upload is explicitly enabled.
      await sellerEnabledPage.evaluate(() => {
        const button = document.createElement('button');
        button.type = 'button';
        button.dataset.downloadProduct = 'release-gate-download-disabled';
        document.body.append(button);
        button.click();
        button.remove();
      });
      const transferMessage = await sellerEnabledPage.locator('#catalogMsg').textContent();
      const transferCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      if (!transferMessage.includes('ডিজিটাল ফাইল ডাউনলোড সাময়িকভাবে বন্ধ')) failures.push(viewport.name + ' disabled digital transfer did not show its fail-closed message');
      if (transferCalls.some(call => call[0] === 'function' && call[1] === 'download-digital-product')) failures.push(viewport.name + ' disabled digital transfer invoked the download Edge Function');

      // Metadata-write failure must remove the just-uploaded object and must not call the validator.
      await sellerEnabledPage.evaluate(() => { window.__takiyaMetadataFail = true; window.__takiyaValidationFail = false; window.__takiyaStorageRemoveFail = true; });
      await sellerEnabledPage.locator('#productTitle').fill('Metadata Failure Upload Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'metadata-fail.txt',mimeType:'text/plain',buffer:Buffer.from('metadata failure content')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText(/অস্থায়ী ফাইল পরিষ্কার হয়নি/).waitFor();
      const metadataFailureCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      const metadataFailureUploadAt = metadataFailureCalls.findIndex(call => call[0] === 'storage.upload' && call[3] === 'metadata-fail.txt');
      const metadataFailureCleanupAt = metadataFailureCalls.findIndex((call,index) => index > metadataFailureUploadAt && call[0] === 'storage.remove' && call[1] === 'takiya-product-files');
      const metadataFailureValidationAt = metadataFailureCalls.findIndex((call,index) => index > metadataFailureUploadAt && call[0] === 'function' && call[1] === 'validate-product-file');
      if (metadataFailureUploadAt < 0 || metadataFailureCleanupAt < 0 || metadataFailureValidationAt >= 0) failures.push(viewport.name + ' metadata-write failure did not clean the uploaded object before validation was skipped');

      // A rejected cleanup promise must produce the same explicit admin-intervention warning.
      await sellerEnabledPage.evaluate(() => { window.__takiyaMetadataFail = true; window.__takiyaStorageRemoveFail = false; window.__takiyaStorageRemoveThrows = true; });
      await sellerEnabledPage.locator('#productTitle').fill('Metadata Cleanup Network Failure Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'metadata-cleanup-throws.txt',mimeType:'text/plain',buffer:Buffer.from('cleanup network failure content')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText(/অস্থায়ী ফাইল পরিষ্কার হয়নি/).waitFor();
      const thrownCleanupCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      const thrownCleanupUploadAt = thrownCleanupCalls.findIndex(call => call[0] === 'storage.upload' && call[3] === 'metadata-cleanup-throws.txt');
      const thrownCleanupAt = thrownCleanupCalls.findIndex((call,index) => index > thrownCleanupUploadAt && call[0] === 'storage.remove' && call[1] === 'takiya-product-files');
      const thrownCleanupValidationAt = thrownCleanupCalls.findIndex((call,index) => index > thrownCleanupUploadAt && call[0] === 'function' && call[1] === 'validate-product-file');
      if (thrownCleanupUploadAt < 0 || thrownCleanupAt < 0 || thrownCleanupValidationAt >= 0) failures.push(viewport.name + ' thrown Storage cleanup failure did not warn admin and skip validation');

      // A thrown cleanup after byte-validation rejection must keep the listing unpublished and warn Admin.
      await sellerEnabledPage.evaluate(() => {
        window.__takiyaMetadataFail = false;
        window.__takiyaPreviousFileEnabled = false;
        window.__takiyaValidationFail = true;
        window.__takiyaStorageRemoveThrows = true;
      });
      await sellerEnabledPage.locator('#productTitle').fill('Validation Cleanup Network Failure Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'validation-cleanup-throws.txt',mimeType:'text/plain',buffer:Buffer.from('validation cleanup network failure')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText(/নতুন আপলোড পরিষ্কার হয়নি/).waitFor();
      const validationCleanupCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      const validationCleanupStart = validationCleanupCalls.findIndex(call => call[0] === 'storage.upload' && call[3] === 'validation-cleanup-throws.txt');
      if (validationCleanupCalls.some((call,index) => index > validationCleanupStart && call[0] === 'update' && call[1] === 'products' && call[2]?.status === 'pending_review')) failures.push(viewport.name + ' validation cleanup exception incorrectly submitted the listing for review');

      // A thrown cleanup while replacing a file must not submit the new listing for review.
      await sellerEnabledPage.evaluate(() => {
        window.__takiyaPreviousFileEnabled = true;
        window.__takiyaValidationFail = false;
        window.__takiyaStorageRemoveThrows = true;
      });
      await sellerEnabledPage.locator('#productTitle').fill('Old File Cleanup Network Failure Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'old-file-cleanup-throws.txt',mimeType:'text/plain',buffer:Buffer.from('old file cleanup network failure')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText(/পুরোনো ফাইল পরিষ্কার হয়নি/).waitFor();
      const oldCleanupCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      const oldCleanupStart = oldCleanupCalls.findIndex(call => call[0] === 'storage.upload' && call[3] === 'old-file-cleanup-throws.txt');
      if (oldCleanupCalls.some((call,index) => index > oldCleanupStart && call[0] === 'update' && call[1] === 'products' && call[2]?.status === 'pending_review')) failures.push(viewport.name + ' old-file cleanup exception incorrectly submitted the listing for review');

      await sellerEnabledPage.evaluate(() => {
        window.__takiyaStorageRemoveThrows = false;
        window.__takiyaPreviousFileEnabled = false;
      });

      // When replacing an existing file, a validation failure must restore its metadata.
      const restoreStartAt = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls.length);
      await sellerEnabledPage.evaluate(() => {
        window.__takiyaMetadataFail = false;
        window.__takiyaStorageRemoveFail = false;
        window.__takiyaStorageRemoveThrows = false;
        window.__takiyaPreviousFileEnabled = true;
        window.__takiyaValidationFail = true;
      });
      await sellerEnabledPage.locator('#productTitle').fill('Existing File Restore Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'replacement-rejected.txt',mimeType:'text/plain',buffer:Buffer.from('replacement rejected')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText(/ফাইলের সার্ভার-সাইড যাচাই হয়নি/).waitFor();
      const restoreCalls = (await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls)).slice(restoreStartAt);
      if (!restoreCalls.some(call => call[0] === 'upsert' && call[1] === 'product_files' && call[2]?.object_path?.endsWith('/old-file.txt'))) failures.push(viewport.name + ' failed replacement did not restore the previous product-file metadata');
      if (!restoreCalls.some(call => call[0] === 'storage.remove' && call[1] === 'takiya-product-files' && call[2]?.some(path => path.includes('replacement-rejected.txt')))) failures.push(viewport.name + ' failed replacement did not clean only the new uploaded object');
      if (restoreCalls.some(call => call[0] === 'storage.remove' && call[1] === 'takiya-product-files' && call[2]?.some(path => path.endsWith('/old-file.txt')))) failures.push(viewport.name + ' failed replacement incorrectly removed the previous stored object');

      // A validated replacement must remove the previous object before pending-review submission.
      const replacementStartAt = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls.length);
      await sellerEnabledPage.evaluate(() => { window.__takiyaPreviousFileEnabled = true; window.__takiyaValidationFail = false; });
      await sellerEnabledPage.locator('#productTitle').fill('Existing File Replace Success Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'replacement-valid.txt',mimeType:'text/plain',buffer:Buffer.from('replacement valid')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText('ফাইল প্রাইভেট স্টোরেজে যুক্ত হয়েছে এবং পণ্য Admin পর্যালোচনায় জমা হয়েছে।').waitFor();
      const replaceCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      const replacementCalls = replaceCalls.slice(replacementStartAt);
      const oldObjectCleanupAt = replacementCalls.findIndex(call => call[0] === 'storage.remove' && call[1] === 'takiya-product-files' && call[2]?.some(objectPath => objectPath.endsWith('/old-file.txt')));
      const replacementReviewAt = replacementCalls.findIndex(call => call[0] === 'update' && call[1] === 'products' && call[2]?.status === 'pending_review');
      if (oldObjectCleanupAt < 0 || replacementReviewAt < 0 || oldObjectCleanupAt > replacementReviewAt) failures.push(viewport.name + ' successful replacement did not clean the previous object before review submission; removals=' + JSON.stringify(replacementCalls.filter(call => call[0] === 'storage.remove')) + '; fileWrites=' + JSON.stringify(replacementCalls.filter(call => call[1] === 'product_files')));

      const reviewCountBeforeRejectedUpload = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls.filter(call => call[0] === 'update' && call[1] === 'products' && call[2]?.status === 'pending_review').length);
      await sellerEnabledPage.evaluate(() => { window.__takiyaPreviousFileEnabled = false; window.__takiyaValidationFail = true; });
      await sellerEnabledPage.locator('#productTitle').fill('Rejected Seller Upload Test');
      await sellerEnabledPage.locator('#productFile').setInputFiles({name:'rejected-sample.txt',mimeType:'text/plain',buffer:Buffer.from('rejected test content')});
      await sellerEnabledPage.locator('#submitProductBtn').click();
      await sellerEnabledPage.getByText(/ফাইলের সার্ভার-সাইড যাচাই হয়নি/).waitFor();
      const rollbackCalls = await sellerEnabledPage.evaluate(() => window.__takiyaDbCalls);
      if (!rollbackCalls.some(call => call[0] === 'delete' && call[1] === 'product_files')) failures.push(viewport.name + ' failed byte validation did not roll back product file metadata');
      if (!rollbackCalls.some(call => call[0] === 'storage.remove' && call[1] === 'takiya-product-files')) failures.push(viewport.name + ' failed byte validation did not clean up the uploaded object');
      if (rollbackCalls.filter(call => call[0] === 'update' && call[1] === 'products' && call[2]?.status === 'pending_review').length !== reviewCountBeforeRejectedUpload) failures.push(viewport.name + ' failed byte validation incorrectly submitted another product for review');
      await sellerEnabledPage.close();
      const recoveryCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!recoveryCalls.some(call => call[0] === 'updateUser' && call[1] === 'NewSmokePassword123!')) failures.push(viewport.name + ' password recovery completion did not call Auth updateUser');
      const dimensions = await page.evaluate(() => ({ width: document.documentElement.clientWidth, scroll: document.documentElement.scrollWidth }));
      if (dimensions.scroll > dimensions.width + 1) failures.push(viewport.name + ' horizontal overflow: ' + JSON.stringify(dimensions));
      await page.close();
    }
  } finally {
    await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
  if (failures.length) {
    console.error('Browser smoke checks failed:\n' + failures.map(x => ' - ' + x).join('\n'));
    process.exit(1);
  }
  console.log('Browser smoke checks passed at desktop and mobile viewports, including mocked signup, login session, logout, password reset and recovery. Supabase Auth remains mocked; this is not a live Auth/email or provider test.');
}
main().catch(error => { console.error(error); process.exit(1); });
