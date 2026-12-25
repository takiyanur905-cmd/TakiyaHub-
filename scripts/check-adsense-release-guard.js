const fs=require('node:fs');
const js=fs.readFileSync('phase3.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const migration=fs.readFileSync('supabase/ops/drafts/20261225_adsense_readiness.sql','utf8');
const runtime=fs.readFileSync('supabase/tests/adsense_readiness_runtime.sql','utf8');
const privacy=fs.readFileSync('privacy.html','utf8');
const terms=fs.readFileSync('terms.html','utf8');
const editorial=fs.readFileSync('editorial-policy.html','utf8');
const failures=[];
for(const flag of [
 'const ADSENSE_ENABLED = false;',
 'const ADSENSE_PUBLISHER_ID = null;',
 'const ADSENSE_CONSENT_READY = false;',
 'const ADSENSE_SITE_APPROVED = false;'
])if(!js.includes(flag))failures.push('AdSense must remain disabled: '+flag);
if(/adsbygoogle\.js|googlesyndication\.com|ca-pub-[0-9]{16}/i.test(js+'\n'+html)){
 failures.push('AdSense script or publisher code must not be shipped before owner approval');
}
if(fs.existsSync('ads.txt'))failures.push('Do not publish ads.txt until a real Publisher ID is supplied');
for(const slot of ['home_top','market_inline','service_inline','classified_inline']){
 if(!html.includes('data-ad-slot="'+slot+'"'))failures.push('Missing reserved ad slot: '+slot);
}
for(const x of ['about.html','privacy.html','terms.html','contact.html','editorial-policy.html','guides/safe-digital-product-buying.html','guides/choosing-a-service-provider.html','guides/classified-listing-safety.html']){
 if(!fs.existsSync(x))failures.push('Missing AdSense publisher content page: '+x);
}
for(const x of ['id="adPublisherReadinessAdmin"','id="adsensePublisherId"','id="adsenseSiteStatus"','id="adsenseConsentStatus"','data-save-adsense-readiness']){
 if(!html.includes(x))failures.push('Missing Admin publisher readiness UI: '+x);
}
if(!js.includes('async function loadAdSenseReadinessAdmin()')||!js.includes("db.rpc('manage_adsense_readiness'")){
 failures.push('Admin readiness UI must use the server-side readiness RPC');
}
for(const x of [
 'ads_enabled boolean not null default false check (ads_enabled=false)',
 'is_enabled boolean not null default false check (is_enabled=false)',
 "values(true,null,'not_submitted','not_configured',false)",
 'public.manage_adsense_readiness',
 "v_publisher !~ '^pub-[0-9]{16}$'",
 "ads_enabled=false",
 'revoke all on public.ad_publisher_readiness from public,anon,authenticated',
 'revoke all on public.ad_placements from public,anon,authenticated'
])if(!migration.includes(x))failures.push('AdSense readiness SQL contract missing: '+x);
for(const x of [
 'AdSense publisher must start unconfigured and disabled',
 'Expected malformed publisher ID to be rejected',
 'Expected approved site without publisher ID to be rejected',
 'External approval/CMP readiness must still leave ad serving disabled',
 'Expected ads_enabled structural check to reject activation',
 'Non-admin can read publisher readiness'
])if(!runtime.includes(x))failures.push('AdSense runtime Release Gate missing: '+x);
if(!privacy.includes('বর্তমানে TakiyaHub-এ Google AdSense')||!privacy.includes('[যোগাযোগের ইমেইল]'))failures.push('Privacy page must disclose disabled ads and owner contact placeholder');
if(!terms.includes('বর্তমানে তৃতীয় পক্ষের বিজ্ঞাপন সক্রিয় নয়')||!editorial.includes('বর্তমানে TakiyaHub-এ কোনো তৃতীয় পক্ষের বিজ্ঞাপন স্ক্রিপ্ট সক্রিয় নেই'))failures.push('Terms/editorial policy must state the current ad-disabled state');
if(failures.length){console.error('AdSense readiness guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('AdSense readiness guard passed: no ad script, no ads.txt/publisher ID, disabled DB registry, public policy pages and original guides present.');
