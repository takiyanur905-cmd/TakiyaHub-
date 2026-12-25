const fs=require('node:fs');
const sql=fs.readFileSync('supabase/ops/drafts/20261225_service_request_marketplace.sql','utf8');
const app=fs.readFileSync('phase3.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const runtime=fs.readFileSync('supabase/tests/service_request_marketplace_runtime.sql','utf8');
const browser=fs.readFileSync('scripts/browser-smoke.js','utf8');
const executableSql=sql.split('\n').filter(line=>!line.trimStart().startsWith('--')).join('\n');
const failures=[];
for(const token of [
 'create table if not exists public.service_requests',
 'alter table public.service_requests enable row level security',
 'revoke all on public.service_requests from public,anon,authenticated',
 'grant all on public.service_requests to service_role',
 'public.create_service_request',
 'public.get_my_service_requests',
 'public.admin_list_service_requests',
 'public.respond_service_request',
 'public.decline_service_request',
 'public.decide_service_request',
 'public.withdraw_service_request',
 'public.service_requests_anonymize_profile',
 'unique(customer_id,idempotency_key)',
 "p.delivery_type='service' and p.status='published'",
 "s.role='seller' and s.is_active=true",
 'pg_advisory_xact_lock',
 "set status='quoted'",
 "then 'quote_accepted'",
 'before delete on public.profiles'
])if(!sql.includes(token))failures.push('Service request SQL contract missing: '+token);
if(/insert\s+into\s+public\.(orders|ledger_transactions|payment_records)|update\s+public\.(orders|ledger_transactions|payment_records)/i.test(executableSql))
 failures.push('Service request workflow must not create orders, payment records or ledger entries');
for(const token of [
 'data-service-request=',
 'data-service-quote=',
 'data-service-decline=',
 'data-service-decision=',
 'data-service-withdraw=',
 "db.rpc('create_service_request'",
 "db.rpc('get_my_service_requests'",
 "db.rpc('respond_service_request'",
 "db.rpc('decline_service_request'",
 "db.rpc('decide_service_request'",
 "db.rpc('withdraw_service_request'",
 'p_idempotency_key:serviceRequestIdempotencyKey'
])if(!app.includes(token))failures.push('Service request UI contract missing: '+token);
for(const id of ['serviceRequestPanel','serviceRequestText','submitServiceRequestBtn','myServiceRequests','serviceRequestAdminPanel','serviceRequestAdminQueue'])
 if(!html.includes('id="'+id+'"'))failures.push('Service request UI element missing: '+id);
for(const token of [
 'Idempotent service request retry created a duplicate',
 'Changed service request payload unexpectedly reused an idempotency key',
 'Digital product unexpectedly accepted a service request',
 'Unrelated seller unexpectedly quoted another seller request',
 'Unrelated customer can read another customer service request',
 'Customer quote acceptance was not recorded',
 'Service request content was not anonymized after account erasure',
 'Service request unexpectedly created an order',
 'Service request unexpectedly mutated the ledger'
])if(!runtime.includes(token))failures.push('Service request runtime coverage missing: '+token);
for(const token of ["'create_service_request'","'respond_service_request'","'decide_service_request'",'customer-smoke@example.invalid','seller-smoke@example.invalid'])if(!browser.includes(token))failures.push('Browser smoke service request lifecycle coverage missing: '+token);
if(failures.length){console.error('Service request marketplace guard failed:');for(const item of failures)console.error(' - '+item);process.exit(1);}
console.log('Service request marketplace guard passed: private participant RPCs, idempotent requests, seller quotes, customer decisions, erasure and no-money-movement.');
