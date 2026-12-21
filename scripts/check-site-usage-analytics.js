const fs = require('node:fs');
const sql = fs.readFileSync('supabase/migrations/20261222000100_site_usage_analytics.sql', 'utf8');
const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const requiredSql = [
  'create table if not exists public.site_usage_ingest',
  'create table if not exists public.site_usage_daily',
  'create table if not exists public.site_usage_visitors',
  'create table if not exists public.site_usage_unique_visitors',
  'create table if not exists public.site_usage_totals',
  'alter table public.site_usage_ingest enable row level security',
  'create policy site_usage_ingest_insert',
  'create policy site_usage_daily_admin_read',
  'create or replace function public.process_site_usage_event()',
  'revoke all on function public.process_site_usage_event() from public, anon, authenticated',
  'create or replace function public.record_site_visit(p_visitor_id uuid)',
  'grant execute on function public.record_site_visit(uuid) to anon, authenticated',
  'create or replace function public.get_site_usage_stats()',
  "p.role='admin' and p.is_active=true",
  'grant execute on function public.get_site_usage_stats() to authenticated'
];
const missing = requiredSql.filter(value => !sql.includes(value));
if (missing.length) { console.error('Site usage analytics SQL contract missing:', missing.join(' | ')); process.exit(1); }
if (/create or replace function public\.(record_site_visit|get_site_usage_stats)[\s\S]*?security definer/i.test(sql)) {
  console.error('Browser-facing analytics RPCs must remain SECURITY INVOKER.'); process.exit(1);
}
for (const id of ['usageTotalVisits','usageUniqueVisitors','usageTodayVisits','usageTodayVisitors','usageWeekVisits','usageWeekVisitors']) {
  if (!html.includes('id="'+id+'"')) { console.error('Missing usage dashboard DOM ID:', id); process.exit(1); }
}
for (const value of ['record_site_visit','get_site_usage_stats','localStorage','takiyaHubUsageVisitorId']) {
  if (!app.includes(value)) { console.error('Missing usage analytics frontend integration:', value); process.exit(1); }
}
if (/inet_client_addr|request\.headers/i.test(sql)) { console.error('Usage tracking must not collect IP addresses or request headers.'); process.exit(1); }
console.log('Site usage analytics source contract passed.');
