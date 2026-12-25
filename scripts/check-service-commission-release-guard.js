const fs=require('node:fs');
const js=fs.readFileSync('phase3.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const sql=fs.readFileSync('supabase/ops/drafts/20261225_service_commission_preview.sql','utf8');
const runtime=fs.readFileSync('supabase/tests/service_commission_preview_runtime.sql','utf8');
const failures=[];
for(const flag of [
 'const SERVICE_ORDER_REQUEST_ENABLED = false;',
 'const SERVICE_PAYMENT_ENABLED = false;',
 'const SERVICE_COMMISSION_COLLECTION_ENABLED = false;'
])if(!js.includes(flag))failures.push('Service order/payment/commission collection must remain disabled: '+flag);
function body(name,next){
 const start=js.indexOf('async function '+name+'(');
 const end=js.indexOf('async function '+next+'(',start+1);
 return start<0||end<0?'':js.slice(start,end);
}
const order=body('requestServiceOrder','loadAll');
const gate='if(!SERVICE_ORDER_REQUEST_ENABLED||!SERVICE_PAYMENT_ENABLED||!SERVICE_COMMISSION_COLLECTION_ENABLED)';
if(!order.includes(gate)||order.indexOf(gate)>order.indexOf("db.rpc('create_order'")){
 failures.push('Service order creation must be blocked before create_order unless all three release flags are enabled');
}
const save=body('saveServiceCommissionPolicy','requestServiceOrder');
if(!save.includes('if(!isAdmin())return;')||!save.includes("db.rpc('manage_service_commission_policy'")){
 failures.push('Only Admin may configure the service commission preview policy');
}
if(js.includes("db.from('orders').insert")||js.includes("db.from('orders').update")||
   js.includes("db.from('ledger_entries').insert")||js.includes("db.from('payment_records').insert")||
   js.includes("db.rpc('record_verified_order_payment'")){
 failures.push('Service frontend must not write order payment or ledger state');
}
for(const x of ['serviceCommissionAdmin','serviceCommissionBps','serviceCommissionPreviewEnabled','serviceCommissionCollectionStatus','data-save-service-commission']){
 if(!html.includes(x)&&!js.includes(x))failures.push('Missing service commission preview UI hook: '+x);
}
for(const x of [
 'collection_enabled boolean not null default false check (collection_enabled=false)',
 'insert into public.service_commission_policy(singleton,commission_bps,preview_enabled,collection_enabled)',
 'values(true,0,false,false)',
 'public.manage_service_commission_policy',
 'public.get_service_commission_preview',
 'public.is_admin()',
 'v_order.customer_id=auth.uid()',
 "oi.seller_id=auth.uid()",
 "p.delivery_type='service'",
 'floor(v_service_gross::numeric*v_bps/10000)::bigint',
 "'collection_enabled',false",
 "'preview_only',true",
 'revoke all on function public.get_service_commission_preview(uuid) from public,anon,service_role',
 'grant execute on function public.get_service_commission_preview(uuid) to authenticated'
])if(!sql.includes(x))failures.push('Service commission SQL contract missing: '+x);
if(sql.includes('record_verified_order_payment')||sql.includes('ledger_entries'))failures.push('Preview migration must not change payment capture or ledger entries');
for(const x of [
 'Service commission must start at zero, preview-off and collection-off',
 'Mixed order service-only commission preview is incorrect',
 'Digital-only order must not receive service commission',
 'Expected unrelated account preview access to be rejected',
 'Commission preview must not change order/payment/ledger state'
])if(!runtime.includes(x))failures.push('Service commission runtime regression missing: '+x);
if(failures.length){console.error('Service commission release guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('Service commission preview guard passed: order/payment/collection disabled; Admin-only preview policy; no ledger or payment mutation.');
