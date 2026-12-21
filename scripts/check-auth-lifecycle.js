const fs = require('node:fs');

const app = fs.readFileSync('app.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const core = fs.readFileSync('supabase/migrations/20261220000100_core_marketplace.sql', 'utf8');
const failures = [];

const required = [
  [app.includes("db.auth.signUp({email,password,options:{data:{display_name:name}}})"), 'signup must send display name through Auth metadata'],
  [app.includes("db.auth.signInWithPassword({email,password})"), 'password login must use Supabase Auth'],
  [app.includes("db.auth.resetPasswordForEmail(email,{redirectTo:location.origin+location.pathname})"), 'password reset must return to the current app origin/path'],
  [app.includes("db.auth.updateUser({password})"), 'password recovery must update the authenticated user password'],
  [app.includes("event==='PASSWORD_RECOVERY'"), 'Auth state listener must enter password recovery mode'],
  [app.includes("db.auth.onAuthStateChange"), 'Auth state changes must refresh the visible session state'],
  [app.includes("db.auth.signOut()"), 'logout must call Supabase Auth signOut'],
  [app.includes("db.rpc('request_order_refund'") && app.includes("db.rpc('cancel_order_refund_request'"), 'customers must request or cancel their own pending refund through protected RPCs'],
  [app.includes("db.rpc('admin_review_order_refund'") && app.includes("adminRefundQueue"), 'admins must review refund requests through the protected RPC'],
  [html.includes('id="adminRefundQueue"'), 'admin UI must expose the refund review queue'],

  [app.includes("if(!cfg.supabaseUrl||!cfg.supabaseAnonKey)"), 'app must fail closed when public Supabase config is absent'],
  [core.includes("references auth.users(id) on delete cascade") && core.includes("role public.account_role not null default 'customer'"), 'new Auth users must receive a customer profile by default'],
  [core.includes("insert into public.profiles(id, display_name)") && core.includes("new.raw_user_meta_data ->> 'display_name'"), 'profile trigger must create the profile from signup metadata']
];
for (const [ok, message] of required) if (!ok) failures.push(message);

if (!/supabaseUrl:\s*["']["']/.test(config) || !/supabaseAnonKey:\s*["']["']/.test(config)) {
  failures.push('public browser config must remain disconnected until canonical schema selection is approved');
}
if (/(?:service[_-]?role|serviceRole|SUPABASE_SERVICE_ROLE)\\s*[:=]/i.test(config) || /(?:service[_-]?role|serviceRole)\\s*[:=]\\s*['\"][^'\"]+['\"]/i.test(config)) {
  failures.push('service-role credentials must never appear in browser config');
}

if (failures.length) {
  console.error('Auth lifecycle source check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Auth lifecycle source checks passed. Runtime email/session/recovery tests remain outstanding.');
