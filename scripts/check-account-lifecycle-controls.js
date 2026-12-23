const fs = require('node:fs');
const app = fs.readFileSync('app.js','utf8');
const html = fs.readFileSync('index.html','utf8');
const sql = fs.readFileSync('supabase/migrations/20261222203109_account_lifecycle_controls.sql','utf8');
const edge = fs.readFileSync('supabase/functions/process-account-deletion/index.ts','utf8');
const leaseSql = fs.readFileSync('supabase/migrations/20261223082000_account_deletion_worker_atomic_lease.sql','utf8');
const adminStatusSql = fs.readFileSync('supabase/ops/drafts/20261223111000_admin_set_account_status_security.sql.draft','utf8');
const browserConfig = fs.readFileSync('config.js','utf8').split('\n').map(line=>line.split('//')[0]).join('\n');
const requestRpcSection=sql.slice(sql.indexOf('create or replace function public.request_account_reactivation'),sql.indexOf('create or replace function public.cancel_account_deletion'));
const failures=[];
const required=[
 [sql.includes('request_account_reactivation') && sql.includes('request_account_deletion'),'self-service reactivation and deletion requests must exist'],
 [!sql.includes('create or replace function public.deactivate_own_account') && !app.includes("db.rpc('deactivate_own_account'") && !html.includes('deactivateAccountBtn'),'customers must not be able to deactivate their own accounts; Admin controls account status'],
 [sql.includes("now()+interval '30 days'"),'deletion approval must enforce a 30-day cooling-off period'],
 [sql.includes('account_deletion_blockers') && sql.includes('nonzero_seller_payable_balance'),'deletion must be blocked by unresolved marketplace liabilities'],
 [sql.includes('account_deletion_product_files_to_remove') && sql.includes("p.status='archived'") && sql.includes("alr.status in ('processing','completed')"),'deletion must preserve files and paid buyer downloads for archived seller products'],
 [sql.includes('order_item_has_settled_refund') && sql.includes('refund_request_items') && sql.includes("pr.status in ('verified','partially_refunded')"),'settled item refunds must revoke only the refunded item entitlement'],
 [sql.includes("buyer_profile.role='customer' and buyer_profile.is_active=true"),'inactive customers must not access digital downloads'],
 [sql.includes('revoke all on function public.order_item_has_settled_refund(uuid) from public,anon,authenticated'),'optional item-refund helper must not be directly executable by browser roles'],
 [edge.includes('get_account_deletion_product_files'),'worker must enumerate private files through the trusted item-refund-aware RPC'],
 [sql.includes('The last active Admin account cannot be deactivated'),'the final active Admin must be protected'],
 [adminStatusSql.includes('security definer') && adminStatusSql.includes('auth.uid() is null or not public.is_admin()') && adminStatusSql.includes('revoke all on function public.admin_set_account_status(uuid,boolean,text)') && adminStatusSql.includes('grant execute on function public.admin_set_account_status(uuid,boolean,text)'),'Admin status RPC must use owner privileges only after checking the current active Admin identity'],
 [!sql.includes('grant update (is_active) on public.profiles to authenticated'),'authenticated clients must not receive direct is_active column update privileges'],
 [sql.includes('prepare_account_deletion') && sql.includes('complete_account_deletion'),'deletion finalization must be trusted-backend-only and two-phase'],
 [sql.includes('process_account_lifecycle_request') && sql.includes('revoke all on function public.process_account_lifecycle_request() from public,anon,authenticated'),'status changes must be handled by a trigger-only function with no client EXECUTE and no profile column grant'],
 [!requestRpcSection.toLowerCase().includes('security definer'),'user-facing account request RPCs must remain invoker-security'],
 [app.includes("db.rpc('request_account_deletion'") && app.includes("db.rpc('request_account_reactivation'"),'account owner request controls must be wired in the UI'],
 [app.includes('verifyAccountLifecyclePassword') && html.includes('accountLifecyclePassword'),'sensitive owner actions must require password reauthentication'],
 [app.includes('const expectedUserId=user?.id') && app.includes('data.user.id!==expectedUserId') && app.includes("await db.auth.signOut()"),'password reauthentication must verify the returned Auth identity matches the current account and fail closed on mismatch'],
 [app.includes("admin_review_account_lifecycle_request") && app.includes("admin_set_account_status"),'Admin controls must be wired in the UI'],
 [html.includes('accountLifecyclePanel') && html.includes('adminLifecycleRequests'),'owner and Admin lifecycle panels must exist'],
 [edge.includes('auth.admin.deleteUser') && edge.includes('true'),'final Auth removal must use Supabase Auth soft deletion'],
 [edge.includes('account_deletion_blockers') && edge.includes('scheduled_for'),'worker must recheck blockers and cooling-off before deletion'],
 [edge.includes('Deno.env.get("FRONTEND_URL")') && edge.includes('"Access-Control-Allow-Origin": configuredOrigin') && !edge.includes('"Access-Control-Allow-Origin": "*"'),'worker CORS must be restricted to the configured frontend origin'],
 [edge.includes('Refund item schema is unavailable; deletion remains blocked') && edge.includes('refunds.error') && edge.includes('failBeforePrepare'),'missing or failed refund-schema checks must fail closed'],
 [edge.includes('refund_request_items').toString() && edge.includes('Refund item schema is unavailable'),'worker must require the item-level refund schema before deletion'],
 [sql.includes("to_regclass('public.refund_request_items') is null") && sql.includes('Refund schema is unavailable; account deletion is blocked'),'database deletion RPC must independently fail closed when refund schema is missing'],
 [leaseSql.includes('account_deletion_worker_claims') && leaseSql.includes('claimed_until'),'worker claims must be isolated in a backend-only lease table'],
 [leaseSql.includes('on conflict(request_id) do update') && leaseSql.includes('claimed_until<=now()'),'worker claim acquisition must be atomic and reclaim only expired leases'],
 [leaseSql.includes('prepared_at is null') && leaseSql.includes('release_account_deletion_claim'),'preparation-free failures must release their lease without undoing prepared work'],
 [leaseSql.includes('revoke all on function public.claim_account_deletion(uuid,uuid) from public,anon,authenticated') && leaseSql.includes('grant execute on function public.claim_account_deletion(uuid,uuid) to service_role'),'worker claim RPC must be service-role-only'],
 [edge.includes('claim_account_deletion') && edge.includes('renew_account_deletion_claim') && edge.includes('release_account_deletion_claim'),'Edge worker must claim, renew and safely release leases'],
 [edge.includes('p_claim_token: claimToken') && edge.includes('paths.length; start += 100'),'Edge worker must use its unguessable claim token and renew before bounded Storage batches'],
 [leaseSql.includes('p_request_id uuid,p_claim_token uuid') && leaseSql.includes('complete_account_deletion(') && leaseSql.includes('get_account_deletion_product_files('),'prepare and complete RPCs must require the active worker claim token'],
  [!(/service_role|SUPABASE_SERVICE_ROLE/i.test(browserConfig)),'service-role credentials must not appear in browser config']
];
for(const [ok,message] of required)if(!ok)failures.push(message);
if(failures.length){console.error('Account lifecycle contract failed:\\n- '+failures.join('\\n- '));process.exit(1);}
console.log('Account lifecycle source contract passed; hosted Edge Function deployment and Auth deletion remain release-gated.');
