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
window.__takiyaRpcCalls = [];
window.__takiyaServiceRequest = null;
window.__takiyaRole = 'customer';
window.__takiyaSession = null;
window.supabase = { createClient: () => {
  const query = (table) => {
    const filters = {};
    const q = { select(){return q}, eq(key,value){filters[key]=value;return q}, neq(){return q}, in(){return q}, order(){return q}, range(){return q}, limit(){return q}, insert(){return q}, upsert(){return q}, update(){return q}, delete(){return q}, maybeSingle(){return Promise.resolve({data:table==='profiles'?{display_name:'Smoke User',phone:null,role:window.__takiyaRole,is_active:true}:null,error:null})}, then(resolve,reject){const data=table==='products'&&filters.delivery_type==='service'?[{id:'service-smoke-id',title:'Smoke logo service',summary:'A browser-smoke service listing with enough detail.',category:'design',price_minor:10000}]:[];return Promise.resolve({data,error:null}).then(resolve,reject)} };
    return q;
  };
  return {
    auth: {
      async getSession(){return {data:{session:window.__takiyaSession},error:null}},
      async getUser(){return {data:{user:window.__takiyaSession?.user||null},error:null}},
      onAuthStateChange(callback){window.__takiyaAuthCallbacks ||= [];window.__takiyaAuthCallbacks.push(callback);return {data:{subscription:{unsubscribe(){}}}}},
      async signUp(args){window.__takiyaAuthCalls.push(['signUp',args.email]);return {data:{user:null,session:null},error:null}},
      async signInWithPassword(args){window.__takiyaAuthCalls.push(['signInWithPassword',args.email]);window.__takiyaRole=args.email.startsWith('seller-')?'seller':args.email.startsWith('admin-')?'admin':'customer';const user={id:'smoke-user',email:args.email,email_confirmed_at:null};window.__takiyaSession={user};for(const callback of window.__takiyaAuthCallbacks||[])callback('SIGNED_IN',window.__takiyaSession);return {data:{user,session:window.__takiyaSession},error:null}},
      async resetPasswordForEmail(email,options){window.__takiyaAuthCalls.push(['resetPasswordForEmail',email,options?.redirectTo]);return {data:{},error:null}},
      async resend(args){window.__takiyaAuthCalls.push(['resend',args.type,args.email]);return {data:{},error:null}},
      async updateUser(args){window.__takiyaAuthCalls.push(['updateUser',args.password||null,args.email||null]);return {data:{},error:null}},
      async signOut(){window.__takiyaAuthCalls.push(['signOut']);window.__takiyaSession=null;for(const callback of window.__takiyaAuthCallbacks||[])callback('SIGNED_OUT',null);return {error:null}}
    },
    from(table){return query(table)},
    rpc:async(name,args)=>{window.__takiyaRpcCalls.push([name,args]);if(name==='get_my_service_requests')return {data:window.__takiyaServiceRequest?[window.__takiyaServiceRequest]:[],error:null};if(name==='create_service_request'){window.__takiyaServiceRequest={id:'service-smoke-id',product_id:args.p_product_id,product_title_snapshot:'Smoke logo service',product_price_snapshot_minor:10000,currency:'BDT',request_text:args.p_request_text,status:'submitted',quoted_price_minor:null,seller_response:null,created_at:new Date().toISOString()};return {data:'service-smoke-id',error:null};}if(name==='respond_service_request'){window.__takiyaServiceRequest.status='quoted';window.__takiyaServiceRequest.quoted_price_minor=args.p_quote_minor;window.__takiyaServiceRequest.seller_response=args.p_response;return {data:true,error:null};}if(name==='decide_service_request'){window.__takiyaServiceRequest.status=args.p_accept?'quote_accepted':'quote_declined';return {data:true,error:null};}if(name==='decline_service_request'||name==='withdraw_service_request')return {data:true,error:null};if(name==='admin_list_service_requests')return {data:window.__takiyaServiceRequest?[window.__takiyaServiceRequest]:[],error:null};return {data:null,error:null}},
    storage:{from(){return {upload:async()=>({data:null,error:null}),createSignedUrl:async()=>({data:{signedUrl:'#'},error:null}),remove:async()=>({data:[],error:null})}}}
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
      await page.goto('http://127.0.0.1:4173/index.html', { waitUntil: 'networkidle' });
      await page.getByRole('heading', { name: 'দক্ষতা, ডিজিটাল পণ্য আর সেবার এক জায়গা' }).waitFor();
      await page.locator('#market').waitFor({state:'hidden'});
      if (viewport.name === 'mobile') {
        await page.locator('#mobileNavToggle').click();
        if (await page.locator('#primaryNav').isVisible() !== true) failures.push('mobile navigation toggle did not open the menu');
      }
      await page.locator('#primaryNav a[href="#market"]').click();
      await page.getByText('প্রকাশিত ডিজিটাল পণ্য ও সেবা').waitFor();
      if (await page.locator('#market').isVisible() !== true) failures.push(viewport.name + ' market route did not become visible');
      for (const route of ['services','classifieds','directory','jobs','leads']) {
        await page.evaluate(value => { location.hash = value; }, route);
        await page.locator('#' + route).waitFor({state:'visible'});
        if (await page.locator('#' + route).isVisible() !== true) failures.push(viewport.name + ' Phase 3 route did not become visible: ' + route);
      }
      await page.evaluate(() => { location.hash = 'home'; });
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
      await page.evaluate(() => (window.__takiyaAuthCallbacks||[]).forEach(callback => callback('PASSWORD_RECOVERY', { user: { id: 'smoke-user' } })));
      await page.locator('#recoveryPanel').waitFor({state:'visible'});
      await page.locator('#newPassword').fill('NewSmokePassword123!');
      await page.locator('#saveNewPasswordBtn').click();
      // Successful recovery intentionally hides the recovery panel; assert the state transition, not hidden copy visibility.
      await page.locator('#recoveryPanel').waitFor({state:'hidden'});
      const recoveryCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!recoveryCalls.some(call => call[0] === 'updateUser' && call[1] === 'NewSmokePassword123!')) failures.push(viewport.name + ' password recovery completion did not call Auth updateUser');
      await page.locator('#authEmail').fill('customer-smoke@example.invalid');
      await page.locator('#authPassword').fill('SmokeTestPassword123!');
      await page.locator('#loginBtn').click();
      await page.locator('#logoutBtn').waitFor({state:'visible'});
      await page.evaluate(() => { location.hash = 'services'; });
      await page.locator('[data-service-request="service-smoke-id"]').waitFor({state:'visible'});
      await page.locator('[data-service-request="service-smoke-id"]').click();
      await page.locator('#serviceRequestText').fill('I need a logo for a small shop and want to discuss the complete design scope.');
      await page.locator('#submitServiceRequestBtn').click();
      await page.locator('#myServiceRequests').getByText('Smoke logo service').waitFor();
      let serviceCalls = await page.evaluate(() => window.__takiyaRpcCalls);
      if (!serviceCalls.some(call => call[0] === 'create_service_request' && call[1].p_product_id === 'service-smoke-id' && call[1].p_request_text.length >= 20)) failures.push(viewport.name + ' customer service request did not call create_service_request');
      await page.locator('#logoutBtn').click();
      await page.evaluate(() => { location.hash = 'account'; });
      await page.locator('#authPanel').waitFor({state:'visible'});
      await page.locator('#authEmail').fill('seller-smoke@example.invalid');
      await page.locator('#authPassword').fill('SmokeTestPassword123!');
      await page.locator('#loginBtn').click();
      await page.locator('#logoutBtn').waitFor({state:'visible'});
      await page.evaluate(() => { location.hash = 'services'; });
      await page.locator('#serviceQuoteAmount_service-smoke-id').fill('6500');
      await page.locator('#serviceQuoteResponse_service-smoke-id').fill('I can deliver the requested logo concept with two revisions.');
      await page.locator('[data-service-quote="service-smoke-id"]').click();
      serviceCalls = await page.evaluate(() => window.__takiyaRpcCalls);
      if (!serviceCalls.some(call => call[0] === 'respond_service_request' && call[1].p_request_id === 'service-smoke-id')) failures.push(viewport.name + ' seller quote did not call respond_service_request');
      await page.locator('#logoutBtn').click();
      await page.evaluate(() => { location.hash = 'account'; });
      await page.locator('#authPanel').waitFor({state:'visible'});
      await page.locator('#authEmail').fill('customer-smoke@example.invalid');
      await page.locator('#authPassword').fill('SmokeTestPassword123!');
      await page.locator('#loginBtn').click();
      await page.locator('#logoutBtn').waitFor({state:'visible'});
      await page.evaluate(() => { location.hash = 'services'; });
      await page.locator('[data-service-decision="service-smoke-id"][data-accept="true"]').click();
      serviceCalls = await page.evaluate(() => window.__takiyaRpcCalls);
      if (!serviceCalls.some(call => call[0] === 'decide_service_request' && call[1].p_accept === true)) failures.push(viewport.name + ' customer quote acceptance did not call decide_service_request');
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
