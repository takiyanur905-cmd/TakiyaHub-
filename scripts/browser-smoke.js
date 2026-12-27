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
window.__takiyaAdminMode = window.__takiyaAdminMode === true;
window.__takiyaProducts = window.__takiyaProducts || [];
window.__takiyaManualMethods = window.__takiyaManualMethods || [];
window.__takiyaManualQueue = window.__takiyaManualQueue || [];
window.__takiyaOrder = window.__takiyaOrder || {id:'smoke-order',order_number:'TH-SMOKE-1',customer_id:'smoke-customer',total_minor:9900,currency:'BDT',status:'pending_payment'};
window.supabase = { createClient: () => {
  const query = (table) => {
    const q = { updateValue:null, insertValue:null, select(){return q}, eq(column,value){q.filters=q.filters||[];q.filters.push([column,value]);return q}, neq(){return q}, in(){return q}, order(){return q}, range(){return q}, limit(){return q}, insert(value){q.insertValue=value;window.__takiyaDbCalls.push(['insert',table,value]);return q}, upsert(value){window.__takiyaDbCalls.push(['upsert',table,value]);return q}, update(value){q.updateValue=value;window.__takiyaDbCalls.push(['update',table,value]);return q}, delete(){window.__takiyaDbCalls.push(['delete',table]);return q}, maybeSingle(){const productId=q.filters?.find(([column])=>column==='product_id')?.[1];const insertedId='smoke-product-'+window.__takiyaDbCalls.filter(call=>call[0]==='insert'&&call[1]==='products').length;const data=table==='profiles'?{display_name:window.__takiyaSellerMode?'Smoke Seller':'Smoke Customer',phone:null,role:window.__takiyaAdminMode?'admin':window.__takiyaSellerMode?'seller':'customer',is_active:true}:table==='product_files'&&window.__takiyaPreviousFileEnabled&&productId?{product_id:productId,object_path:productId+'/old-file.txt',original_name:'old-file.txt',mime_type:'text/plain',byte_size:8,uploaded_by:'smoke-seller',bucket_id:'takiya-product-files'}:table==='products'&&q.insertValue?{id:insertedId,status:q.insertValue.status}:table==='products'&&q.updateValue?.status==='pending_review'?{id:'smoke-product',status:'pending_review'}:null;return Promise.resolve({data,error:null})}, single(){return Promise.resolve({data:table==='orders'?window.__takiyaOrder:null,error:null})}, then(resolve,reject){const last=window.__takiyaDbCalls[window.__takiyaDbCalls.length-1];const result=window.__takiyaMetadataFail&&last?.[0]==='upsert'&&last?.[1]==='product_files'?{data:null,error:{message:'metadata write rejected'}} :{data:table==='products'?(window.__takiyaProducts||[]):[],error:null};return Promise.resolve(result).then(resolve,reject)} };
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
    rpc:async(name,args)=>{window.__takiyaDbCalls.push(['rpc',name,args]);return name==='create_order'?{data:window.__takiyaOrder.id,error:null}:{data:null,error:null}},
    functions:{invoke:async(name,args)=>{window.__takiyaDbCalls.push(['function',name,args]);if(name==='manual-payment'){const body=args?.body||{};if(body.action==='methods')return {data:{methods:window.__takiyaManualMethods||[]},error:null};if(body.action==='submit')return {data:{submission:{id:'smoke-manual-submission'}},error:null};if(body.action==='review_queue')return {data:{submissions:window.__takiyaManualQueue||[]},error:null};if(body.action==='review')return {data:{success:true,payment_id:'smoke-manual-payment',decision:body.decision},error:null};return {data:{error:'unsupported mock action'},error:null};}return window.__takiyaValidationFail?{data:{validated:false},error:null}:{data:{validated:true},error:null}}},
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
      await page.locator('#paymentReturnNotice').filter({hasText:'Redirect পেমেন্ট নিশ্চিত করে না'}).waitFor();
      if ((await page.evaluate(() => window.location.search)).includes('payment=return')) failures.push(viewport.name + ' payment-return query was not cleared after showing the safe notice');
      await page.getByRole('heading', { name: 'দক্ষতা, ডিজিটাল পণ্য আর সেবার এক জায়গা' }).waitFor();
      await page.locator('#market').waitFor({state:'hidden'});
      if (viewport.name === 'mobile') {
        await page.locator('#mobileNavToggle').click();
        if (await page.locator('#primaryNav').isVisible() !== true) failures.push('mobile navigation toggle did not open the menu');
      }
      await page.locator('#primaryNav a[href="#market"]').click();
      await page.getByText('প্রকাশিত ডিজিটাল পণ্য ও সেবা').waitFor();
      if (await page.locator('#market').isVisible() !== true) failures.push(viewport.name + ' market route did not become visible');
      await page.goBack();
      await page.getByRole('heading', { name: 'দক্ষতা, ডিজিটাল পণ্য আর সেবার এক জায়গা' }).waitFor();
      if (viewport.name === 'mobile') {
        await page.locator('#mobileNavToggle').click();
        if (await page.locator('#primaryNav').isVisible() !== true) failures.push('mobile navigation toggle did not reopen the menu');
        await page.locator('#primaryNav a[href="#help"]').click();
        await page.locator('#help h2').waitFor({state:'visible'});
        if (await page.locator('#primaryNav').isVisible()) failures.push('mobile navigation did not close after route selection');
      }
      await page.locator('header a.btn.primary[href="#account"]').click();
      await page.locator('#authPanel').waitFor({state:'visible'});

      if (await page.locator('#customerRefundPanel').count() !== 1) failures.push(viewport.name + ' customer refund panel is missing');
      if (await page.locator('#adminRefundQueue').count() !== 1) failures.push(viewport.name + ' admin refund queue is missing');
      await page.locator('#userBadge').filter({hasText:'অতিথি'}).waitFor();
      await page.locator('header a.btn.primary[href="#account"]').click();
      await page.locator('#authPanel').waitFor({state:'visible'});
      await page.locator('#authName').fill('Smoke Customer');
      await page.locator('#authEmail').fill('browser-smoke@example.invalid');
      await page.locator('#authPassword').fill('SmokeTestPassword123!');
      await page.locator('#signupBtn').click();
      await page.getByText('অ্যাকাউন্টের অনুরোধ গ্রহণ করা হয়েছে। Inbox ও Spam ফোল্ডার দেখে ইমেইল নিশ্চিত করুন।').waitFor();
      const calls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!calls.some(call => call[0] === 'signUp' && call[1] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' signup button did not call Auth signUp');
      await page.locator('#loginBtn').click();
      await page.locator('#logoutBtn').waitFor({state:'visible'});
      await page.locator('#resendConfirmationBtn').waitFor({state:'visible'});
      await page.locator('#resendConfirmationBtn').click();
      await page.locator('#accountEmailInput').fill('new-smoke@example.invalid');
      await page.locator('#requestEmailChangeBtn').click();
      const accountCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!accountCalls.some(call => call[0] === 'resend' && call[1] === 'signup' && call[2] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' resend confirmation did not call Auth resend');
      if (!accountCalls.some(call => call[0] === 'updateUser' && call[2] === 'new-smoke@example.invalid')) failures.push(viewport.name + ' email change did not call Auth updateUser with the new address');
      const loginCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!loginCalls.some(call => call[0] === 'signInWithPassword' && call[1] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' login button did not call Auth signInWithPassword');
      await page.locator('#logoutBtn').click();
      await page.locator('#authPanel').waitFor({state:'visible'});
      await page.locator('#logoutBtn').waitFor({state:'hidden'});
      const logoutCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!logoutCalls.some(call => call[0] === 'signOut')) failures.push(viewport.name + ' logout did not call Auth signOut');
      await page.locator('#resetBtn').click();
      await page.getByText('ইমেইল ঠিক থাকলে পাসওয়ার্ড রিসেট লিংক পাঠানো হবে।').waitFor();
      const lifecycleCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      const resetCall = lifecycleCalls.find(call => call[0] === 'resetPasswordForEmail');
      if (!resetCall || resetCall[1] !== 'browser-smoke@example.invalid' || !resetCall[2]?.startsWith('http://127.0.0.1:4173/')) failures.push(viewport.name + ' password reset did not request an app-origin recovery redirect');
      await page.evaluate(() => window.__takiyaAuthCallback?.('PASSWORD_RECOVERY', { user: { id: 'smoke-user' } }));
      await page.locator('#recoveryPanel').waitFor({state:'visible'});
      await page.locator('#newPassword').fill('NewSmokePassword123!');
      await page.locator('#saveNewPasswordBtn').click();
      // Successful recovery intentionally hides the recovery panel; assert the state transition, not hidden copy visibility.
      await page.locator('#recoveryPanel').waitFor({state:'hidden'});
      // Exercise Manual Payment customer checkout with no enabled provider: it must not create an order.
      const manualDisabledPage = await browser.newPage({ viewport: { width: viewport.width, height: viewport.height } });
      manualDisabledPage.on('pageerror', error => failures.push(viewport.name + ' Manual Payment disabled page error: ' + error.message));
      await manualDisabledPage.addInitScript(() => {
        window.__takiyaSession = {user:{id:'smoke-customer',email:'manual-customer@example.invalid',email_confirmed_at:'2026-01-01T00:00:00Z'}};
        window.__takiyaProducts = [{id:'manual-product',title:'Manual Payment Test Product',summary:'Test product',description:'Test description',category:'Templates',price_minor:9900,currency:'BDT',delivery_type:'service',published_at:'2026-01-01T00:00:00Z'}];
        window.__takiyaManualMethods = [];
        sessionStorage.setItem('takiyahub_cart_v1',JSON.stringify([['manual-product',1]]));
      });
      await manualDisabledPage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route => route.fulfill({status:200,contentType:'application/javascript',body:supabaseStub}));
      await manualDisabledPage.goto('http://127.0.0.1:4173/index.html#market', { waitUntil: 'networkidle' });
      await manualDisabledPage.locator('#manualCheckoutBtn').waitFor({state:'visible'});
      await manualDisabledPage.waitForFunction(() => !document.querySelector('#manualCheckoutBtn').disabled);
      await manualDisabledPage.locator('#manualCheckoutBtn').click();
      await manualDisabledPage.getByText('এখন কোনো Provider-approved bKash PRA বা Nagad Merchant পদ্ধতি চালু নেই। কোনো অর্ডার তৈরি হয়নি।').waitFor();
      const disabledManualCalls = await manualDisabledPage.evaluate(() => window.__takiyaDbCalls);
      if (disabledManualCalls.some(call => call[0] === 'rpc' && call[1] === 'create_order')) failures.push(viewport.name + ' disabled Manual Payment created an order');
      await manualDisabledPage.close();

      // Exercise the customer claim path with a deterministic, provider-approved test method.
      const manualCustomerPage = await browser.newPage({ viewport: { width: viewport.width, height: viewport.height } });
      manualCustomerPage.on('pageerror', error => failures.push(viewport.name + ' Manual Payment customer page error: ' + error.message));
      manualCustomerPage.on('console', msg => { if (msg.type() === 'error') failures.push(viewport.name + ' Manual Payment customer console error: ' + msg.text()); });
      await manualCustomerPage.addInitScript(() => {
        window.__takiyaSession = {user:{id:'smoke-customer',email:'manual-customer@example.invalid',email_confirmed_at:'2026-01-01T00:00:00Z'}};
        window.__takiyaProducts = [{id:'manual-product',title:'Manual Payment Test Product',summary:'Test product',description:'Test description',category:'Templates',price_minor:9900,currency:'BDT',delivery_type:'service',published_at:'2026-01-01T00:00:00Z'}];
        window.__takiyaManualMethods = [{provider:'bkash',account_type:'pra',recipient_name:'TakiyaHub Test Recipient',account_number:'01712345678'}];
        sessionStorage.setItem('takiyahub_cart_v1',JSON.stringify([['manual-product',1]]));
      });
      await manualCustomerPage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route => route.fulfill({status:200,contentType:'application/javascript',body:supabaseStub}));
      await manualCustomerPage.goto('http://127.0.0.1:4173/index.html#market', { waitUntil: 'networkidle' });
      await manualCustomerPage.waitForFunction(() => !document.querySelector('#manualCheckoutBtn').disabled);
      await manualCustomerPage.locator('#manualCheckoutBtn').click();
      await manualCustomerPage.locator('#manualReceiverDetails').waitFor();
      const displayedManualReceiver = await manualCustomerPage.locator('#manualReceiverDetails').textContent();
      if (!displayedManualReceiver?.includes('TakiyaHub Test Recipient')) failures.push(viewport.name + ' Manual Payment did not display the server-provided recipient details');
      await manualCustomerPage.locator('#manualTransactionId').fill('TXN-123456');
      await manualCustomerPage.locator('#manualSenderLast4').fill('4321');
      await manualCustomerPage.locator('#submitManualClaim').click();
      await manualCustomerPage.getByText(/তথ্য জমা হয়েছে। Reference:/).waitFor();
      const customerManualCalls = await manualCustomerPage.evaluate(() => window.__takiyaDbCalls);
      const createManualOrder = customerManualCalls.findIndex(call => call[0] === 'rpc' && call[1] === 'create_order');
      const submitManualClaim = customerManualCalls.findIndex(call => call[0] === 'function' && call[1] === 'manual-payment' && call[2]?.body?.action === 'submit');
      if (createManualOrder < 0 || submitManualClaim < 0 || createManualOrder >= submitManualClaim) failures.push(viewport.name + ' Manual Payment customer flow did not create the order before submitting the claim');
      if (customerManualCalls.some(call => call[0] === 'insert' && ['payment_records','ledger_journals'].includes(call[1]))) failures.push(viewport.name + ' customer browser attempted a direct payment or ledger write');
      await manualCustomerPage.close();

      // Exercise the Admin review queue; approval must require a matching receiver and verified amount.
      const manualAdminPage = await browser.newPage({ viewport: { width: viewport.width, height: viewport.height } });
      manualAdminPage.on('pageerror', error => failures.push(viewport.name + ' Manual Payment Admin page error: ' + error.message));
      manualAdminPage.on('console', msg => { if (msg.type() === 'error') failures.push(viewport.name + ' Manual Payment Admin console error: ' + msg.text()); });
      await manualAdminPage.addInitScript(() => {
        window.__takiyaAdminMode = true;
        window.__takiyaSession = {user:{id:'smoke-admin',email:'manual-admin@example.invalid',email_confirmed_at:'2026-01-01T00:00:00Z'}};
        window.__takiyaManualQueue = [{id:'smoke-submission',order_id:'smoke-order',customer_id:'smoke-customer',provider:'bkash',transaction_id_normalized:'TXN-123456',claimed_amount_minor:9900,claimed_at:'2026-01-01T00:00:00Z',status:'submitted'}];
      });
      await manualAdminPage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route => route.fulfill({status:200,contentType:'application/javascript',body:supabaseStub}));
      await manualAdminPage.goto('http://127.0.0.1:4173/index.html#admin', { waitUntil: 'networkidle' });
      await manualAdminPage.locator('#manualPaymentQueue').getByText('TXN-123456').waitFor();
      const approveButton = manualAdminPage.locator('[data-manual-review="smoke-submission"][data-decision="approve"]');
      await manualAdminPage.locator('#manualReviewReason-smoke-submission').fill('Verified against the test wallet statement.');
      await approveButton.click();
      await manualAdminPage.getByText('Approve করতে statement-এ receiver match ও verified amount আবশ্যক।').waitFor();
      let adminManualCalls = await manualAdminPage.evaluate(() => window.__takiyaDbCalls);
      if (adminManualCalls.some(call => call[0] === 'function' && call[1] === 'manual-payment' && call[2]?.body?.action === 'review')) failures.push(viewport.name + ' Admin approval bypassed receiver/amount confirmation');
      await manualAdminPage.locator('#manualReceiverMatch-smoke-submission').check();
      await manualAdminPage.locator('#manualVerifiedAmount-smoke-submission').fill('99.00');
      await approveButton.click();
      await manualAdminPage.getByText('সিদ্ধান্ত সংরক্ষিত হয়েছে।').waitFor();
      adminManualCalls = await manualAdminPage.evaluate(() => window.__takiyaDbCalls);
      const approvedReview = adminManualCalls.find(call => call[0] === 'function' && call[1] === 'manual-payment' && call[2]?.body?.action === 'review');
      if (!approvedReview || approvedReview[2].body.receiver_matches !== true || approvedReview[2].body.verified_amount_minor !== 9900 || approvedReview[2].body.decision !== 'approve') failures.push(viewport.name + ' Admin approval did not submit exact verified receiver/amount evidence');
      await manualAdminPage.close();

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
      await sellerPage.locator('#sellerProductPanel').waitFor({state:'visible'});
      await sellerPage.locator('#productTitle').fill('Seller Upload Gate Test');
      await sellerPage.locator('#productCategory').fill('Templates');
      await sellerPage.locator('#productPrice').fill('10');
      await sellerPage.locator('#productSummary').fill('A sufficiently long seller upload test summary.');
      await sellerPage.locator('#productDescription').fill('A sufficiently detailed description for the seller upload release gate browser test.');
      await sellerPage.locator('#productFile').setInputFiles({name:'sample.txt',mimeType:'text/plain',buffer:Buffer.from('safe test content')});
      await sellerPage.locator('#submitProductBtn').click();
      await sellerPage.getByText('ডিজিটাল ফাইল আপলোড এখনো চালু নয়।').waitFor();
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
