const fs = require('node:fs');

const app = fs.readFileSync('app.js', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const core = fs.readFileSync('supabase/migrations/20261220000100_core_marketplace.sql', 'utf8');
const failures = [];

const required = [
  [
    /db\.auth\.signUp\(\{\s*email,\s*password,\s*options:\s*\{\s*data:\s*\{\s*display_name:\s*name\s*\},\s*emailRedirectTo:\s*location\.origin\s*\+\s*location\.pathname\s*\}\s*\}\)/.test(app),
    'signup must send display name metadata and return confirmation to the current app origin/path'
  ],
  [app.includes("db.auth.signInWithPassword({email,password})"), 'password login must use Supabase Auth'],
  [app.includes("db.auth.resetPasswordForEmail(email,{redirectTo:location.origin+location.pathname})"), 'password reset must return to the current app origin/path'],
  [app.includes("db.auth.updateUser({password})"), 'password recovery must update the authenticated user password'],
  [app.includes("event==='PASSWORD_RECOVERY'"), 'Auth state listener must enter password recovery mode'],
  [app.includes("db.auth.onAuthStateChange"), 'Auth state changes must refresh the visible session state'],
  [app.includes("db.auth.signOut()"), 'logout must call Supabase Auth signOut'],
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
console.log('Auth lifecycle source checks passed. Runtime email/session/recovery tests remain outstanding.');
