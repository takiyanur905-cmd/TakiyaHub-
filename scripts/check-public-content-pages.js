'use strict';
const fs = require('node:fs');
const path = require('node:path');
const root = process.cwd();
const required = [
  'public.html','about.html','contact.html','privacy.html','terms.html',
  'affiliate-disclosure.html','guides/index.html','guides/digital-safety.html',
  'guides/choose-ebook.html','guides/sell-digital-work.html','guides/affiliate-basics.html'
];
const fail = message => { console.error('FAIL:', message); process.exitCode = 1; };
for (const file of required) {
  const full = path.join(root, file);
  if (!fs.existsSync(full)) { fail('Missing public page: '+file); continue; }
  const html = fs.readFileSync(full, 'utf8');
  if (!/<html lang="bn">/i.test(html)) fail(file+': missing Bengali html lang');
  if (!/<title>[^<]{8,}<\/title>/i.test(html)) fail(file+': missing useful title');
  if (!/<meta name="description" content="[^"]{40,}">/i.test(html)) fail(file+': missing useful meta description');
  if (!/<link rel="canonical" href="https:\/\/takiyanur905-cmd\.github\.io\/TakiyaHub-\//i.test(html)) fail(file+': missing canonical URL');
  if (!/<meta name="robots" content="index,follow">/i.test(html)) fail(file+': missing index/follow directive');
  for (const match of html.matchAll(/(?:href|src)="([^"]+)"/g)) {
    const target = match[1];
    if (/^(?:https?:|mailto:|tel:|#|data:|javascript:)/i.test(target)) continue;
    const clean = target.split('#')[0].split('?')[0];
    if (!clean) continue;
    const resolved = path.resolve(path.dirname(full), clean);
    if (!resolved.startsWith(root+path.sep) && resolved !== root) fail(file+': unsafe local path '+target);
    else if (!fs.existsSync(resolved)) fail(file+': broken local reference '+target);
  }
}
const publicHub=fs.readFileSync(path.join(root,'public.html'),'utf8');
for (const phrase of ['নতুন checkout/order তৈরি','পেমেন্ট গেটওয়ে বর্তমানে সক্রিয় নয়','বিক্রেতার নতুন ডিজিটাল ফাইল আপলোড বন্ধ','লাইভ অবস্থা যাচাই করা হয়নি']) {
  if (!publicHub.includes(phrase)) fail('public.html: missing explicit inactive-feature disclosure: '+phrase);
}
const terms=fs.readFileSync(path.join(root,'terms.html'),'utf8');
for (const phrase of ['নতুন checkout/order তৈরি ও পেমেন্ট গেটওয়ে বর্তমানে সক্রিয় নয়','বিক্রেতার নতুন ডিজিটাল ফাইল আপলোডও বন্ধ','DIGITAL_FILE_TRANSFER_ENABLED = false','ডাউনলোড চালু আছে বলে ধরে নেওয়া যাবে না']) {
  if (!terms.includes(phrase)) fail('terms.html: missing disabled digital-delivery restriction: '+phrase);
}
const sitemapPath = path.join(root,'sitemap.xml');
if (!fs.existsSync(sitemapPath)) fail('Missing sitemap.xml');
else {
  const xml=fs.readFileSync(sitemapPath,'utf8');
  for (const file of required) {
    const url='https://takiyanur905-cmd.github.io/TakiyaHub-/'+file;
    if (!xml.includes('<loc>'+url+'</loc>')) fail('Sitemap missing '+url);
  }
  if ((xml.match(/<url>/g)||[]).length !== required.length) fail('Sitemap URL count does not match public page inventory');
}
const robots=fs.existsSync(path.join(root,'robots.txt'))?fs.readFileSync(path.join(root,'robots.txt'),'utf8'):'';
if (!robots.includes('Sitemap: https://takiyanur905-cmd.github.io/TakiyaHub-/sitemap.xml')) fail('robots.txt sitemap declaration missing');
const appSource=fs.readFileSync(path.join(root,'app.js'),'utf8');
if (!/const DIGITAL_FILE_TRANSFER_ENABLED = false;/.test(appSource)) fail('app.js: buyer download/transfer must remain fail-closed for this release');
const login=fs.readFileSync(path.join(root,'index.html'),'utf8');
if (!login.includes('body:not(.is-authenticated)>header{display:none!important}') || !login.includes('id="authPanel"')) fail('Existing login-only signed-out experience changed unexpectedly');

const deployRoot=path.join(root,'cloudflare-public-site');
const deployPages=[
  'index.html','about.html','contact.html','privacy.html','terms.html',
  'affiliate-disclosure.html','guides/index.html','guides/digital-safety.html',
  'guides/choose-ebook.html','guides/sell-digital-work.html','guides/affiliate-basics.html','404.html'
];
for (const file of deployPages) {
  const full=path.join(deployRoot,file);
  if (!fs.existsSync(full)) { fail('Missing separate public-site page: '+file); continue; }
  const html=fs.readFileSync(full,'utf8');
  if (!/<html lang="bn">/i.test(html)) fail('cloudflare-public-site/'+file+': missing Bengali html lang');
  if (!/<title>[^<]{5,}<\/title>/i.test(html)) fail('cloudflare-public-site/'+file+': missing title');
  if (!/<meta name="description" content="[^"]{40,}">/i.test(html)) fail('cloudflare-public-site/'+file+': missing useful meta description');
  const expectedRobots = file === '404.html' ? 'noindex,follow' : 'index,follow';
  if (!html.includes('<meta name="robots" content="'+expectedRobots+'">')) fail('cloudflare-public-site/'+file+': expected robots directive '+expectedRobots);
  if (/<script\b/i.test(html)) fail('cloudflare-public-site/'+file+': unexpected script on static public site');
  if (!html.includes('class="skip-link"') || !html.includes('href="#main-content"')) fail('cloudflare-public-site/'+file+': missing skip-to-content link');
  if (!/<main\b[^>]*id="main-content"/.test(html)) fail('cloudflare-public-site/'+file+': main content landmark missing stable target');
  if (file !== '404.html' && !html.includes('নতুন checkout/order তৈরি ও পেমেন্ট গেটওয়ে বর্তমানে সক্রিয় নয়; বিক্রেতার নতুন ডিজিটাল ফাইল আপলোড বন্ধ; buyer download/transfer-ও বর্তমান অ্যাপের সোর্সে বন্ধ (`DIGITAL_FILE_TRANSFER_ENABLED = false`)।')) fail('cloudflare-public-site/'+file+': missing complete inactive-feature footer notice');
  if (/rel="canonical"/i.test(html)) fail('cloudflare-public-site/'+file+': canonical must wait for confirmed deployment hostname');
  for (const match of html.matchAll(/href="([^"]+)"/g)) {
    const target=match[1];
    if (/^(?:https?:|mailto:|tel:|#)/i.test(target)) continue;
    const clean=target.split('#')[0].split('?')[0];
    if (!clean) continue;
    const resolved=clean.startsWith('/')?path.resolve(deployRoot,clean.replace(/^\/+/,'')):path.resolve(path.dirname(full),clean);
    if (!resolved.startsWith(deployRoot+path.sep) && resolved!==deployRoot) fail('cloudflare-public-site/'+file+': unsafe local path '+target);
    else if (!fs.existsSync(resolved)) fail('cloudflare-public-site/'+file+': broken local reference '+target);
  }
}
const deployHome=fs.existsSync(path.join(deployRoot,'index.html'))?fs.readFileSync(path.join(deployRoot,'index.html'),'utf8'):'';
for (const phrase of ['নতুন checkout/order তৈরি ও পেমেন্ট গেটওয়ে বর্তমানে সক্রিয় নয়','বিক্রেতার নতুন ডিজিটাল ফাইল আপলোড বন্ধ','buyer download/transfer-ও বর্তমান অ্যাপের সোর্সে বন্ধ']) {
  if (!deployHome.includes(phrase)) fail('cloudflare-public-site/index.html: missing disabled-feature disclosure: '+phrase);
}
for (const phrase of ['নতুন checkout/order তৈরি ও পেমেন্ট গেটওয়ে বর্তমানে সক্রিয় নয়','DIGITAL_FILE_TRANSFER_ENABLED = false','ডাউনলোড চালু আছে বলে ধরে নেওয়া যাবে না']) {
  if (!deployHome.includes(phrase)) fail('cloudflare-public-site/index.html: missing source-accurate buyer-download status: '+phrase);
}
const deployTerms=fs.existsSync(path.join(deployRoot,'terms.html'))?fs.readFileSync(path.join(deployRoot,'terms.html'),'utf8'):'';
for (const phrase of ['নতুন checkout/order তৈরি ও পেমেন্ট গেটওয়ে বর্তমানে সক্রিয় নয়','DIGITAL_FILE_TRANSFER_ENABLED = false','ডাউনলোড চালু আছে বলে ধরে নেওয়া যাবে না']) {
  if (!deployTerms.includes(phrase)) fail('cloudflare-public-site/terms.html: missing source-accurate delivery caveat: '+phrase);
}
if (!deployHome.includes('মার্কেটপ্লেস লগইন')) fail('cloudflare-public-site/index.html: Marketplace login destination missing');
if (!fs.existsSync(path.join(deployRoot,'_headers'))) fail('Separate public site missing Cloudflare _headers file');
if (!fs.existsSync(path.join(deployRoot,'robots.txt'))) fail('Separate public site missing root robots.txt');
if (!fs.existsSync(path.join(deployRoot,'DEPLOYMENT-README.md'))) fail('Separate public site deployment instructions missing');
const deployCss=fs.existsSync(path.join(deployRoot,'public.css'))?fs.readFileSync(path.join(deployRoot,'public.css'),'utf8'):'';
if (!deployCss.includes(':focus-visible')) fail('Separate public site CSS missing visible keyboard focus styles');
if (!deployCss.includes('.skip-link:focus')) fail('Separate public site CSS missing visible skip-link focus state');
if (!deployCss.includes('prefers-reduced-motion')) fail('Separate public site CSS missing reduced-motion support');

if (!process.exitCode) console.log('PASS: original public pages, SEO metadata, sitemap, login-only boundary, separate static public-site package, local links, and disabled-feature disclosures.');
