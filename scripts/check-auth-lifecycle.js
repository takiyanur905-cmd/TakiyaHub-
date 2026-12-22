const fs = require('node:fs');

const app = fs.readFileSync('app.js', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const core = fs.readFileSync('supabase/migrations/20261220000100_core_marketplace.sql', 'utf8');
const profileGrants = fs.readFileSync('supabase/migrations/20261220001100_profiles_self_update_column_grants.sql', 'utf8');
const failures = [];

const required = [
  [app.includes("db.auth.signUp({email,password,options:{data:{display_name:name}}})"), 'signup must send display name through Auth metadata'],
  [app.includes("db.auth.signInWithPassword({email,password})"), 'password login must use Supabase Auth'],
  [app.includes("db.auth.resetPasswordForEmail(email,{redirectTo:location.origin+location.pathname})"), 'password reset must return to the current app origin/path'],
  [app.includes("db.auth.updateUser({password})"), 'password recovery must update the authenticated user password'],
  [app.includes("if(!recoveryMode||!recoveryUserId)") && app.includes("session.user.id!==recoveryUserId"), 'password changes must require the same active recovery session that received PASSWORD_RECOVERY'],
  [app.includes("event==='PASSWORD_RECOVERY'&&session?.user?.id") && app.includes("event==='SIGNED_OUT'"), 'recovery state must be bound to the Auth event session and cleared on sign-out'],
  [app.includes("event==='PASSWORD_RECOVERY'"), 'Auth state listener must enter password recovery mode'],
  [app.includes("db.auth.onAuthStateChange"), 'Auth state changes must refresh the visible session state'],
  [app.includes("db.auth.signOut()"), 'logout must call Supabase Auth signOut'],
  [app.includes("db.from('profiles').update({display_name:displayName,phone:phone||null}).eq('id',expectedUserId).select('id').maybeSingle()"), 'profile updates must be scoped to the authenticated user and limited to editable fields'],
  [app.includes("select('display_name,phone,role,is_active')"), 'profile lifecycle must load the current phone and display name'],
  [profileGrants.includes('grant update (display_name, phone) on table public.profiles to authenticated') && !profileGrants.includes('grant update on table public.profiles to authenticated'), 'authenticated users may update only display_name and phone columns'],
  [app.includes("if(!cfg.supabaseUrl||!cfg.supabaseAnonKey)"), 'app must fail closed when public Supabase config is absent'],
  [core.includes("references auth.users(id) on delete cascade") && core.includes("role public.account_role not null default 'customer'"), 'new Auth users must receive a customer profile by default'],
  [core.includes("insert into public.profiles(id, display_name)") && core.includes("new.raw_user_meta_data ->> 'display_name'"), 'profile trigger must create the profile from signup metadata']
];
for (const [ok, message] of required) if (!ok) failures.push(message);

// The canonical Marketplace Supabase project has been owner-approved and its
// browser config contains only the public URL and publishable/anon key.
// Keep the app fail-closed when either value is missing or malformed.
const urlLine = config.split('\n').find(line => line.includes('supabaseUrl:'));
const keyLine = config.split('\n').find(line => line.includes('supabaseAnonKey:'));
if (!urlLine || !urlLine.includes('https://') || !urlLine.includes('.supabase.co')) {
  failures.push('public browser config must contain the approved Supabase project URL');
}
if (!keyLine || (!keyLine.includes('sb_publishable_') && !keyLine.includes('eyJ'))) {
  failures.push('public browser config must contain a Supabase publishable or anon key');
}
if ([urlLine || '', keyLine || ''].some(line =>
  line.includes('service_role') || line.includes('serviceRole') || line.includes('SUPABASE_SERVICE_ROLE')
)) {
  failures.push('service-role credentials must never appear in browser config');
}

if (failures.length) {
  console.error('Auth lifecycle source check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Auth lifecycle source checks passed. Browser tests mock Auth and profile writes; live email/session delivery remains unverified.');
