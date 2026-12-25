const fs=require('node:fs');
const sql=fs.readFileSync('supabase/ops/drafts/20261225_sponsored_ad_campaigns.sql','utf8');
const test=fs.readFileSync('supabase/tests/sponsored_ad_campaigns_runtime.sql','utf8');
const app=fs.readFileSync('app.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const failures=[];
for(const x of [
 "('home_banner_7d','Homepage sponsored banner · 7 days','home_banner',7,0,'BDT',false)",
 "('catalog_featured_7d','Featured catalogue placement · 7 days','catalog_featured',7,0,'BDT',false)",
 'unique(advertiser_id,idempotency_key)',
 'unique(provider,provider_reference)',
 'public.manage_sponsored_ad_plan',
 'Placement does not match sponsored plan',
 'This sponsored plan must remain a seven-day placement',
 'public.request_sponsored_ad_campaign',
 'public.review_sponsored_ad_campaign',
 'public.record_sponsored_ad_payment',
 "auth.role() is distinct from 'service_role'",
 'p_amount_minor is distinct from v_campaign.amount_minor',
 "v_campaign.review_status is distinct from 'approved'",
 'with (security_barrier=true)',
 "c.review_status='approved' and c.payment_status='paid'",
 'revoke all on public.sponsored_ad_campaigns from public,anon,authenticated'
])if(!sql.includes(x))failures.push('Sponsored campaign SQL contract missing: '+x);
for(const x of [
 'Sponsored plans must start inactive and unpriced',
 'Clients must not write sponsored campaign or plan tables directly',
 'Idempotent retry created another campaign',
 'Expected changed payload with reused idempotency key to fail',
 'Expected sponsored plan placement mismatch to fail',
 'Expected sponsored plan duration mismatch to fail',
 'Expected non-seller request to fail',
 'Expected mismatched payment amount to fail',
 'Expected unapproved campaign payment to fail',
 'Approved paid sponsored campaign missing from public inventory',
 'Client must not execute verified-payment RPC'
])if(!test.includes(x))failures.push('Sponsored campaign runtime coverage missing: '+x);
for(const x of [
 "db.from('sponsored_ad_inventory')",
 'data-sponsored-review=',
 'p_idempotency_key:sponsoredCampaignRequestKey',
 'sponsoredCampaignRequestPayload!==requestPayload',
 'homeHost.innerHTML=renderSponsored(homeRows)',
 'planCode.onchange=applyPlan',
 'p_is_active:isActive',
 "placement_code==='home_banner'",
 "placement_code==='catalog_featured'"
])if(!app.includes(x))failures.push('Sponsored Ads UI contract missing: '+x);
for(const x of ['sellerSponsoredAdsPanel','adminSponsoredPlanPrice','adminSponsoredCampaigns','requestSponsoredAdBtn','homeSponsoredInventory','adminSponsoredPlanActive'])if(!html.includes(x))failures.push('Sponsored Ads UI element missing: '+x);
if(failures.length){console.error('Sponsored Ads draft guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('Sponsored Ads draft guard passed: inactive pricing defaults, owner-only campaign requests, admin review, service-role verified payment, and placement-specific public inventory.');
