'use strict';
const fs = require('node:fs');
const path = require('node:path');
const root = process.cwd();
const required = [
  'public.html','about.html','contact.html','privacy.html','terms.html',
  'affiliate-disclosure.html','guides/index.html','guides/digital-safety.html',
  'guides/choose-ebook.html','guides/sell-digital-work.html'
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
for (const phrase of ['পেমেন্ট গেটওয়ে','ক্রেতার ডিজিটাল ডাউনলোড/ডেলিভারি','বিক্রেতার নতুন ডিজিটাল ফাইল আপলোড','বর্তমানে সক্রিয় নয়']) {
  if (!publicHub.includes(phrase)) fail('public.html: missing explicit inactive-feature disclosure: '+phrase);
}
const terms=fs.readFileSync(path.join(root,'terms.html'),'utf8');
for (const phrase of ['ক্রেতার ডিজিটাল ফাইল ডাউনলোড/ডেলিভারি বর্তমানে চালু নয়','বিক্রেতার নতুন ডিজিটাল ফাইল আপলোডও বন্ধ']) {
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
const login=fs.readFileSync(path.join(root,'index.html'),'utf8');
if (!login.includes('body:not(.is-authenticated)>header{display:none!important}') || !login.includes('id="authPanel"')) fail('Existing login-only signed-out experience changed unexpectedly');
console.log('PASS: public Bengali pages, SEO metadata, internal links, sitemap, robots, and login-only Marketplace boundary.');
