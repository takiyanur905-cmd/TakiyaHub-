const fs=require('node:fs');
const js=fs.readFileSync('phase3.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const migration=fs.readFileSync('supabase/ops/drafts/20261225_sponsored_campaign_readiness.sql','utf8');
const runtime=fs.readFileSync('supabase/tests/sponsored_campaign_readiness_runtime.sql','utf8');
const page=fs.readFileSync('sponsored.html','utf8');
const failures=[];
for(const flag of [
 'const SPONSORED_CAMPAIGN_REQUEST_ENABLED = false;',
 'const SPONSORED_CAMPAIGN_PAYMENT_ENABLED = false;',
 'const SPONSORED_CAMPAIGN_PUBLISH_ENABLED = false;'
])if(!js.includes(flag))failures.push('Sponsored request/payment/publication must remain disabled: '+flag);
const requestStart=js.indexOf('async function requestSponsoredCampaign(');
const requestEnd=js.indexOf('async function reviewSponsoredCampaign(',requestStart);
const requestBody=js.slice(requestStart,requestEnd);
const gate='if(!SPONSORED_CAMPAIGN_REQUEST_ENABLED||!SPONSORED_CAMPAIGN_PAYMENT_ENABLED||!SPONSORED_CAMPAIGN_PUBLISH_ENABLED)';
if(requestStart<0||requestEnd<0||!requestBody.includes(gate)||requestBody.indexOf(gate)>requestBody.indexOf("db.rpc('submit_sponsored_campaign'")){
 failures.push('Campaign request must be blocked before the submit RPC unless all release flags are enabled');
}
if(!js.includes('async function loadSponsoredCampaignAdmin()')||!js.includes("db.rpc('review_sponsored_campaign'")){
 failures.push('Admin campaign review UI must use the review RPC');
}
if(!html.includes('id="sponsoredCampaignAdmin"')||!html.includes('id="sponsoredCampaignList"')||!html.includes('data-submit-sponsored')||!html.includes('data-review-sponsored')){
 failures.push('Sponsored campaign request and Admin review UI are incomplete');
}
if(!html.includes('data-submit-sponsored disabled'))failures.push('Public campaign request control must remain disabled');
for(const x of [
 'request_enabled boolean not null default false check (request_enabled=false)',
 'payment_enabled boolean not null default false check (payment_enabled=false)',
 'publish_enabled boolean not null default false check (publish_enabled=false)',
 'is_enabled boolean not null default false check (is_enabled=false)',
 'public.submit_sponsored_campaign',
 'public.review_sponsored_campaign',
 'owner_id=auth.uid() or public.is_admin()',
 "if not public.is_admin() then raise exception 'Admin permission required'; end if;"
])if(!migration.includes(x))failures.push('Sponsored campaign SQL contract missing: '+x);
if(migration.includes('create table if not exists public.sponsored_campaign_impressions')||migration.includes('create table if not exists public.sponsored_campaign_click_events')||migration.includes('record_verified_order_payment')){
 failures.push('Sponsored draft must not create tracking or payment capture');
}
for(const x of [
 'Sponsored campaign request/payment/publication must start disabled',
 'Expected sponsored campaign submission to remain disabled',
 'Quoted campaign must remain unpublished and unpaid',
 'Expected sponsored campaign publication check to reject activation',
 'Expected sponsored request flag check to reject activation',
 'Expected non-admin campaign review to be rejected'
])if(!runtime.includes(x))failures.push('Sponsored campaign runtime Release Gate missing: '+x);
if(!page.includes('কোনো Sponsored campaign প্রকাশিত নয়')||!page.includes('payment ও publication'))failures.push('Sponsored information page must state no active campaigns and disabled payment/publication');
if(!html.includes('sponsored.html'))failures.push('Main site must link to sponsored disclosure/information page');
if(failures.length){console.error('Sponsored campaign release guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('Sponsored campaign guard passed: request/payment/publication disabled; Admin quote/review only; no public campaign or tracking.');
