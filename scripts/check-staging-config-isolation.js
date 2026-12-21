const fs = require('node:fs');

const config = fs.readFileSync('config.js', 'utf8');
const failures = [];
const urlMatch = config.match(/supabaseUrl:\s*["'](https:\/\/([a-z0-9]+)\.supabase\.co)["']/i);
const keyMatch = config.match(/supabaseAnonKey:\s*["']([^"']+)["']/);

const canonicalProjectRef = 'botosranvfrifjfudbtc';
const legacyProjectRef = 'gfayftyjrbpxnajxtcve';

if (!urlMatch) {
  failures.push('staging config must contain one valid Supabase project URL');
} else {
  const projectRef = urlMatch[2].toLowerCase();
  if (projectRef === canonicalProjectRef || projectRef === legacyProjectRef) {
    failures.push('staging config must not point to the canonical primary or incompatible legacy project');
  }
}

if (!keyMatch || !keyMatch[1].startsWith('sb_publishable_')) {
  failures.push('staging browser config must use a Supabase publishable key');
} else if (/service_role|secret/i.test(keyMatch[1])) {
  failures.push('staging browser config must never contain a service-role or secret key');
}

if (!config.includes('window.TAKIYAHUB_CONFIG')) {
  failures.push('staging config must expose the expected browser configuration object');
}

if (failures.length) {
  console.error('Staging configuration isolation check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}

console.log('Staging config is distinct from the canonical and legacy project refs and uses a public publishable key.');
console.log('This source check does not prove that the referenced hosted project exists or is schema-compatible.');
