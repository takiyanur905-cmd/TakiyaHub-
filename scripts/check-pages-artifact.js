const fs = require('node:fs');
const path = require('node:path');
const artifact = path.resolve('_site');
const expected = [
  'about.html',
  'affiliate-disclosure.html',
  'app.js',
  'config.js',
  'contact.html',
  'index.html',
  'navigation.js',
  'policies.html',
  'privacy.html',
  'refund.html',
  'seller-agreement.html',
  'terms.html',
];
const actual = fs.readdirSync(artifact).sort();
if (JSON.stringify(actual) !== JSON.stringify(expected)) {
  throw new Error(\`Unexpected Pages artifact files: \${actual.join(', ')}\`);
}
for (const name of expected) {
  if (!fs.statSync(path.join(artifact, name)).isFile()) {
    throw new Error(\`Pages artifact entry is not a regular file: \${name}\`);
  }
}
const config = fs.readFileSync(path.join(artifact, 'config.js'), 'utf8');
if (!config.includes('https://sgtxegownblxckdxlmbs.supabase.co')) {
  throw new Error('Pages artifact does not target the canonical TakiyaHub Supabase project');
}
if (!/sb_publishable_[A-Za-z0-9_-]+/.test(config)) {
  throw new Error('Pages artifact is missing a Supabase publishable key');
}
const executableConfig = config.split('\n').filter((line) => !line.trimStart().startsWith('//')).join('\n');
if (/service_role|sb_secret_|SUPABASE_SERVICE_ROLE_KEY/i.test(executableConfig)) {
  throw new Error('Pages artifact contains a forbidden Supabase service-role/secret marker');
}
for (const page of expected.filter((name) => name.endsWith('.html'))) {
  const html = fs.readFileSync(path.join(artifact, page), 'utf8');
  for (const match of html.matchAll(/href=["']\.\/([^"'?#]+)["']/g)) {
    const target = match[1];
    if (!expected.includes(target)) {
      throw new Error(\`Broken local Pages link in \${page}: \${target}\`);
    }
  }
}
const index = fs.readFileSync(path.join(artifact, 'index.html'), 'utf8');
if (!index.includes('href="./policies.html"')) {
  throw new Error('Main site footer is missing the policy-center link');
}
console.log('GitHub Pages artifact checks passed: exact public files, local policy links, canonical project, publishable key only.');
