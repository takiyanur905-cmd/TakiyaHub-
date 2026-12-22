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
window.__takiyaSession = null;
window.supabase = { createClient: () => {
  const query = () => {
    const q = { select(){return q}, eq(){return q}, neq(){return q}, in(){return q}, order(){return q}, limit(){return q}, insert(){return q}, upsert(){return q}, update(values){q.updateValues=values;return q}, delete(){return q}, maybeSingle(){if(q.updateValues){window.__takiyaDbCalls.push(['profileUpdate',q.updateValues]);return Promise.resolve({data:{id:'smoke-user'},error:null})}return Promise.resolve({data:null,error:null})}, then(resolve,reject){return Promise.resolve({data:[],error:null}).then(resolve,reject)} };
    return q;
  };
  return {
    auth: {
      async getSession(){return {data:{session:window.__takiyaSession},error:null}},
      onAuthStateChange(callback){window.__takiyaAuthCallback=callback;return {data:{subscription:{unsubscribe(){}}}}},
      async signUp(args){window.__takiyaAuthCalls.push(['signUp',args.email]);return {data:{user:null,session:null},error:null}},
      async signInWithPassword(args){window.__takiyaAuthCalls.push(['signInWithPassword',args.email]);const user={id:'smoke-user',email:args.email};window.__takiyaSession={user};return {data:{user,session:window.__takiyaSession},error:null}},
      async resetPasswordForEmail(email,options){window.__takiyaAuthCalls.push(['resetPasswordForEmail',email,options?.redirectTo]);return {data:{},error:null}},
      async updateUser(args){window.__takiyaAuthCalls.push(['updateUser',args.password]);return {data:{},error:null}},
      async signOut(){window.__takiyaAuthCalls.push(['signOut']);window.__takiyaSession=null;return {error:null}}
    },
    from(){return query()},
    rpc:async()=>({data:null,error:null}),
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
      await page.getByText('প্রকাশিত ডিজিটাল পণ্য ও সেবা').waitFor();
      if (await page.locator('#customerRefundPanel').count() !== 1) failures.push(viewport.name + ' customer refund panel is missing');
      if (await page.locator('#adminRefundQueue').count() !== 1) failures.push(viewport.name + ' admin refund queue is missing');
      await page.locator('#userBadge').filter({hasText:'অতিথি'}).waitFor();
      await page.locator('header a.btn.primary[href="#account"]').click();
      await page.locator('#authPanel').waitFor({state:'visible'});
      await page.locator('#authEmail').fill('browser-smoke@example.invalid');
      await page.locator('#authPassword').fill('SmokeTestPassword123!');
      await page.locator('#signupBtn').click();
      await page.getByText('অনুরোধ সম্পন্ন। ইমেইল কনফার্মেশন লাগতে পারে।').waitFor();
      const calls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!calls.some(call => call[0] === 'signUp' && call[1] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' signup button did not call Auth signUp');
      await page.locator('#loginBtn').click();
      await page.locator('#logoutBtn').waitFor({state:'visible'});
      const loginCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!loginCalls.some(call => call[0] === 'signInWithPassword' && call[1] === 'browser-smoke@example.invalid')) failures.push(viewport.name + ' login button did not call Auth signInWithPassword');
      await page.locator('#profileDisplayName').fill('Browser Smoke User');
      await page.locator('#profilePhone').fill('+8801700000000');
      await page.locator('#saveProfileBtn').click();
      await page.getByText('প্রোফাইল হালনাগাদ হয়েছে।').waitFor();
      const profileWrites = await page.evaluate(() => window.__takiyaDbCalls);
      const profileWrite = profileWrites.find(call => call[0] === 'profileUpdate');
      if (!profileWrite || profileWrite[1].display_name !== 'Browser Smoke User' || profileWrite[1].phone !== '+8801700000000') failures.push(viewport.name + ' profile edit did not persist the permitted display_name and phone fields');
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
      await page.evaluate(() => { window.__takiyaSession={user:{id:'smoke-user'}}; window.__takiyaAuthCallback?.('PASSWORD_RECOVERY', window.__takiyaSession); });
      await page.locator('#recoveryPanel').waitFor({state:'visible'});
      await page.locator('#newPassword').fill('NewSmokePassword123!');
      await page.locator('#saveNewPasswordBtn').click();
      // Successful recovery intentionally hides the recovery panel; assert the state transition, not hidden copy visibility.
      await page.locator('#recoveryPanel').waitFor({state:'hidden'});
      const recoveryCalls = await page.evaluate(() => window.__takiyaAuthCalls);
      if (!recoveryCalls.some(call => call[0] === 'updateUser' && call[1] === 'NewSmokePassword123!')) failures.push(viewport.name + ' password recovery completion did not call Auth updateUser');
      // A recovery event for one identity must not authorize a password change under another active session.
      await page.evaluate(() => {
        window.__takiyaSession={user:{id:'different-session-user'}};
        window.__takiyaAuthCallback?.('PASSWORD_RECOVERY', {user:{id:'recovery-owner-user'}});
      });
      await page.locator('#recoveryPanel').waitFor({state:'visible'});
      await page.locator('#newPassword').fill('MustNotBeApplied123!');
      await page.locator('#saveNewPasswordBtn').click();
      await page.locator('#recoveryPanel').waitFor({state:'hidden'});
      const rejectedRecovery = await page.evaluate(() => window.__takiyaAuthCalls.filter(call => call[0] === 'updateUser'));
      if (rejectedRecovery.length !== 1) failures.push(viewport.name + ' mismatched recovery session reached Auth updateUser');
      const mismatchMessage = await page.locator('#recoveryMsg').textContent();
      if (!mismatchMessage?.includes('Recovery session')) failures.push(viewport.name + ' mismatched recovery session did not show a safe rejection message');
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
  console.log('Browser smoke checks passed at desktop and mobile viewports, including mocked signup, login session, profile update, logout, password reset and recovery. Supabase Auth remains mocked; this is not a live Auth/email or provider test.');
}
main().catch(error => { console.error(error); process.exit(1); });
