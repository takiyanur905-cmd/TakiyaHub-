const fs = require('node:fs');
const app = fs.readFileSync('app.js','utf8');
const html = fs.readFileSync('index.html','utf8');
const sql = fs.readFileSync('supabase/ops/drafts/20261222000100_account_lifecycle_controls.sql.draft','utf8');
const edge = fs.readFileSync('supabase/functions/process-account-deletion/index.ts','utf8');
const leaseSql = fs.readFileSync('supabase/ops/drafts/20261222000200_account_deletion_worker_lease.sql.draft','utf8');
const clientWriteSql = fs.readFileSync('supabase/ops/drafts/20261222000500_account_lifecycle_client_write_privileges.sql.draft','utf8');
const clientWriteTest = fs.readFileSync('supabase/tests/account_lifecycle_client_write_privileges_runtime.sql','utf8');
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
 [edge.includes('account_deletion_product_files_to_remove'),'worker must delete only files without existing paid/completed orders'],
 [sql.includes('The last active Admin account cannot be deactivated'),'the final active Admin must be protected'],
 [!sql.includes('grant update (is_active) on public.profiles to authenticated'),'authenticated clients must not receive direct is_active column update privileges'],
 [sql.includes('prepare_account_deletion') && sql.includes('complete_account_deletion'),'deletion finalization must be trusted-backend-only and two-phase'],
 [leaseSql.includes('claim_account_deletion') && leaseSql.includes('renew_account_deletion_claim') && leaseSql.includes('worker_claimed_until'),'deletion Worker must use atomic, renewable database leases'],
 [leaseSql.includes("and scheduled_for is not null and scheduled_for<=now()") && leaseSql.includes("if v_due is null or v_due>now()") && fs.readFileSync('supabase/tests/account_deletion_worker_lease_renewal_runtime.sql','utf8').includes('Expired processing request bypassed the cooling-off period'),'deletion retries and expired-lease reclaims must preserve the 30-day cooling-off period'],
 [edge.includes('claim_account_deletion') && edge.includes('renew_account_deletion_claim') && edge.includes('p_claim_token: claimToken') && edge.includes('clearInterval(heartbeat)'),'Edge Worker must claim, renew, and release its lease heartbeat'],
 [edge.includes('lastLeaseRenewalAt') && edge.includes('Date.now() - lastLeaseRenewalAt < 120_000') && edge.includes('leaseIsHealthy()'),'Edge Worker must fail closed when heartbeat confirmation stalls, even if the renewal promise never settles'],
 [edge.indexOf('const initialRenewal = await admin.rpc("renew_account_deletion_claim"') < edge.indexOf('const heartbeat = setInterval') && edge.includes('initialRenewal.data !== true'),'Edge Worker must renew the lease immediately after claim before starting destructive processing'],
 [edge.indexOf('prepare_account_deletion') < edge.indexOf('account_deletion_product_files_to_remove') && edge.includes('.order("bucket_id")') && edge.includes('.order("object_path")'),'private files must be enumerated after account deactivation with stable pagination ordering'],
 [edge.includes('if (!existing.error && !existing.data?.user)'),'ambiguous empty Auth lookup must fail closed'],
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
 [edge.includes('deletion remains blocked') && edge.includes('if (refunds.error) return Response.json'),'missing or failed refund-schema checks must fail closed'],
 [edge.includes('refund_request_items').toString() && edge.includes('Refund item schema is unavailable'),'worker must require the item-level refund schema before deletion'],
 [sql.includes("to_regclass('public.refund_request_items') is null") && sql.includes('Refund schema is unavailable; account deletion is blocked'),'database deletion RPC must independently fail closed when refund schema is missing'],
 [clientWriteSql.includes('revoke insert, update on table public.account_lifecycle_requests') && clientWriteSql.includes('grant update (status)') && clientWriteSql.includes('drop policy if exists account_lifecycle_admin_update'),'lifecycle client writes must be column-limited and Admin direct updates must use the reviewed RPC'],
 [clientWriteTest.includes('worker_claim_token') && clientWriteTest.includes('worker_claimed_until') && clientWriteTest.includes('has_table_privilege') && clientWriteTest.includes('account_lifecycle_admin_update') && clientWriteTest.includes('owner_cancel') && clientWriteTest.includes('cross_owner') && clientWriteTest.includes('admin_direct_update') && clientWriteTest.includes("role='customer'") && clientWriteTest.includes("role='admin'") && clientWriteTest.includes('Owner JWT subject was not applied') && clientWriteTest.includes('Switch back to owner A'),'dedicated runtime assertions must cover lease-field denial, explicit customer/admin fixtures, owner-only cancellation, cross-customer isolation and Admin direct-update denial'],
 [!(/service_role|SUPABASE_SERVICE_ROLE/i.test(browserConfig)),'service-role credentials must not appear in browser config']
];
for(const [ok,message] of required)if(!ok)failures.push(message);
if(failures.length){console.error('Account lifecycle contract failed:\\n- '+failures.join('\\n- '));process.exit(1);}
console.log('Account lifecycle source contract passed; hosted Edge Function deployment and Auth deletion remain release-gated.');
