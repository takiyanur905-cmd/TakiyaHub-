const fs=require('node:fs');
const js=fs.readFileSync('phase3.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const migration=fs.readFileSync('supabase/ops/drafts/20261225_affiliate_partner_readiness.sql','utf8');
const runtime=fs.readFileSync('supabase/tests/affiliate_partner_readiness_runtime.sql','utf8');
const affiliate=fs.readFileSync('affiliate.html','utf8');
const privacy=fs.readFileSync('privacy.html','utf8');
const failures=[];
if(!migration.includes('is_enabled boolean not null default false check (is_enabled=false)'))failures.push('Affiliate publishing must remain structurally disabled');
if(!migration.includes('create or replace view public.active_affiliate_partners')||!migration.includes("where program_status='approved' and is_enabled=true"))failures.push('Public affiliate view must expose approved-and-enabled links only');
if(!migration.includes('public.is_admin()')||!migration.includes('public.manage_affiliate_partner'))failures.push('Affiliate partner registry must be Admin-controlled');
for(const x of [
 "v_url !~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)'",
 "lower(substring(v_url from '^https://([^/?#]+)'))<>lower(p_destination_host)",
 "p_program_status<>'approved' and v_url is not null",
 'revoke all on public.affiliate_partner_registry from public,anon,authenticated',
 'grant select on public.active_affiliate_partners to anon,authenticated'
])if(!migration.includes(x))failures.push('Affiliate URL/security contract missing: '+x);
if(migration.includes('affiliate_click_events')||migration.includes('click_count')||migration.includes('last_clicked_at'))failures.push('Do not create affiliate click tracking in this readiness batch');
if(!js.includes('async function loadAffiliatePartnerAdmin()')||!js.includes("db.rpc('manage_affiliate_partner'"))failures.push('Admin affiliate partner UI must use the server-side RPC');
if(!html.includes('id="affiliatePartnerAdmin"')||!html.includes('data-save-affiliate-partner')||!html.includes('affiliate.html'))failures.push('Affiliate Admin panel and public disclosure link are required');
const affiliateAnchors=html.match(/<a\\b[^>]*data-affiliate-link[^>]*>/gi)||[];
for(const tag of affiliateAnchors)if(!/rel="[^"]*sponsored[^"]*nofollow[^"]*noopener[^"]*"/i.test(tag))failures.push('Every future affiliate anchor must use sponsored nofollow noopener');
if(!affiliate.includes('এখনো কোনো সক্রিয় Affiliate link')||!affiliate.includes('কমিশন পেতে পারে'))failures.push('Affiliate disclosure page must state the current inactive state and possible commission relationship');
if(!privacy.includes('কোনো Affiliate link সক্রিয় নেই')||!privacy.includes('affiliate click tracking'))failures.push('Privacy policy must disclose no current affiliate links/tracking');
for(const x of [
 'Pending affiliate partner must remain unpublished',
 'Approved partner must remain disabled until a separate release',
 'Expected HTTP affiliate URL to be rejected',
 'Expected mismatched affiliate host to be rejected',
 'Expected non-admin affiliate partner update to be rejected',
 'Anonymous visitors can see an unpublished affiliate link'
])if(!runtime.includes(x))failures.push('Affiliate runtime Release Gate missing: '+x);
if(failures.length){console.error('Affiliate release guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('Affiliate readiness guard passed: Admin-only partner registry, approved HTTPS host binding, no public links and no click tracking.');
