const fs=require('node:fs');
const js=fs.readFileSync('phase3.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const sql=fs.readFileSync('supabase/ops/drafts/20261225_classified_promotion_monetization.sql','utf8');
const runtime=fs.readFileSync('supabase/tests/classified_promotion_monetization_runtime.sql','utf8');
const failures=[];
if(!/const\s+CLASSIFIED_PROMOTION_PURCHASE_ENABLED\s*=\s*false\s*;/.test(js))failures.push('classified promotion purchase must remain disabled');
if(!/const\s+CLASSIFIED_PAYMENT_GATEWAY_ENABLED\s*=\s*false\s*;/.test(js))failures.push('classified payment gateway must remain disabled');
function body(name,next){
 const start=js.indexOf('async function '+name+'(');
 const end=js.indexOf('async function '+next+'(',start+1);
 return start<0||end<0?'':js.slice(start,end);
}
const purchase=body('requestClassifiedPromotion','loadAll');
if(!purchase.includes('if(!CLASSIFIED_PROMOTION_PURCHASE_ENABLED||!CLASSIFIED_PAYMENT_GATEWAY_ENABLED)')||
   purchase.indexOf('if(!CLASSIFIED_PROMOTION_PURCHASE_ENABLED||!CLASSIFIED_PAYMENT_GATEWAY_ENABLED)')>purchase.indexOf("db.rpc('create_classified_promotion_order'"))){
 failures.push('promotion order creation must be blocked before the RPC unless both explicit flags are enabled');
}
const admin=body('saveClassifiedPromotionPlan','requestClassifiedPromotion');
if(!admin.includes('if(!isAdmin())return;')||!admin.includes("db.rpc('manage_classified_promotion_plan'")){
 failures.push('only Admin UI may request promotion plan changes');
}
if(js.includes("db.from('classified_promotion_orders').insert")||js.includes("db.from('classified_promotion_orders').update")){
 failures.push('browser must not write promotion order status or payment evidence directly');
}
for(const x of ['classifiedPromotionPlans','classifiedPromotionAdmin','classifiedPromotionAdminList','data-save-classified-plan','data-promote-classified']){
 if(!html.includes(x)&&!js.includes(x))failures.push('missing classified promotion UI hook: '+x);
}
for(const x of [
 'insert into public.classified_promotion_plans',
 "('featured_7d','Featured listing · 7 days',7,0,'BDT',false)",
 "('urgent_7d','Urgent badge · 7 days',7,0,'BDT',false)",
 'unique(provider,provider_reference)',
 'unique(purchaser_id,idempotency_key)',
 'classified_promotion_one_pending_per_listing_plan_idx',
 'public.manage_classified_promotion_plan',
 'public.create_classified_promotion_order',
 'public.record_classified_promotion_payment',
 "auth.role() is distinct from 'service_role'",
 'p_amount_minor is distinct from v_order.amount_minor',
 'classified_active_promotions',
 'security_invoker=true',
 'revoke all on function public.record_classified_promotion_payment(uuid,text,text,bigint,text) from public,anon,authenticated',
 'grant execute on function public.record_classified_promotion_payment(uuid,text,text,bigint,text) to service_role',
 'revoke all on public.classified_promotion_orders from public,anon,authenticated',
])if(!sql.includes(x))failures.push('monetization SQL contract missing: '+x);
for(const x of [
 'No plan is priced or available by default',
 'A non-owner cannot create a promotion order for another user',
 'Idempotent retry created a different promotion order',
 'Clients must not write promotion orders or plans directly',
 'Verified payment did not activate the exact price-snapshot promotion',
 'Expected mismatched payment amount to be rejected',
 'Public catalog cannot see a paid active classified promotion',
 'Anonymous users can read private payment metadata',
])if(!runtime.includes(x))failures.push('classified promotion runtime regression missing: '+x);
if(failures.length){console.error('Classified promotion release guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('Classified promotion release guard passed: prices are Admin-controlled; orders and payment evidence are server-only; purchase and gateway remain disabled.');
