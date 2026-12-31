const fs=require('node:fs');
const sql=fs.readFileSync('supabase/ops/drafts/20261225_affiliate_attribution_preview.sql','utf8');
const test=fs.readFileSync('supabase/tests/affiliate_attribution_preview_runtime.sql','utf8');
const failures=[];
for(const phrase of [
 "status text not null default 'pending'",
 "commission_bps integer not null default 0 check (commission_bps between 0 and 2000)",
 "referred_customer_id uuid not null unique",
 "public.is_admin()",
 "An active customer account is required",
 "Referral attribution must happen before the first order",
 "A referral is already attributed to this account",
 "Self-referral is not allowed",
 "collection_enabled',false",
 "payout_enabled',false",
 "preview_only',true",
 "revoke all on function public.manage_affiliate_account(uuid,text,integer) from public,anon,service_role",
 "grant execute on function public.manage_affiliate_account(uuid,text,integer) to authenticated"
])if(!sql.includes(phrase))failures.push('Affiliate SQL contract missing: '+phrase);
for(const phrase of [
 "Affiliate application must begin pending",
 "Duplicate affiliate application should fail",
 "Duplicate referral attribution should fail",
 "Affiliate commission preview calculation or disabled collection is incorrect",
 "Unrelated order preview should fail",
 "Direct affiliate table mutation must be denied",
 "Affiliate preview must not create payment or ledger records"
])if(!test.includes(phrase))failures.push('Affiliate runtime coverage missing: '+phrase);
if(/insert into public\.(ledger_entries|ledger_transactions|payment_records)|update public\.(orders|payment_records)/i.test(sql))
 failures.push('Affiliate draft must not write payments, orders or ledger entries');
if(failures.length){console.error('Affiliate preview guard failed:');for(const x of failures)console.error(' - '+x);process.exit(1);}
console.log('Affiliate preview guard passed: one-time attribution, Admin-only rates, bounded preview, no payment/ledger/payout writes.');
