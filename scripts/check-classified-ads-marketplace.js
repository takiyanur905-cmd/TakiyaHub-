'use strict';
const fs=require('node:fs');
const sql=fs.readFileSync('supabase/migrations/20261225170000_classified_ads_marketplace.sql','utf8');
const app=fs.readFileSync('app.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const runtime=fs.readFileSync('supabase/tests/classified_ads_marketplace_runtime.sql','utf8');
const required=[
 'create table if not exists public.classified_ads',
 'alter table public.classified_ads enable row level security',
 'revoke all on public.classified_ads from public, anon, authenticated',
 'create or replace view public.classified_ads_public',
 'a.status = \'published\' and p.role = \'seller\' and p.is_active = true',
 'create or replace function public.create_classified_ad',
 'create or replace function public.update_classified_ad',
 'create or replace function public.admin_list_classified_ads',
 'create or replace function public.review_classified_ad',
 'contact_value','pending_review'
];
for(const token of required) if(!sql.includes(token)) throw new Error('Missing classified ads security contract: '+token);
const executableSql=sql.split('\n').filter(line=>!line.trimStart().startsWith('--')).join('\n');
if(/\b(payment|payout|ledger_transactions|sponsored_ad)\b/i.test(executableSql)) throw new Error('Classified core must not implement payment, payout, ledger or ads');
if(!app.includes("db.rpc(rpcName,args)")||!app.includes("data-classified-edit")||!html.includes('id="cancelClassifiedEditBtn"')) throw new Error('Seller edit/resubmission UI must call the owner-only update RPC');
if(!runtime.includes('public.get_my_classified_ads() where id=current_setting')||runtime.includes('from public.classified_ads where seller_id=auth.uid()')) throw new Error('Runtime test must verify seller data through owner-scoped RPCs, not direct base-table reads');
console.log('Classified Ads core static contract passed.');
