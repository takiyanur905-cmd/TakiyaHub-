const fs = require('node:fs');
const path = require('node:path');
const artifact = path.resolve('_site');
const expected = ['app.js', 'config.js', 'index.html', 'navigation.js', 'phase3.js'];
const actual = fs.readdirSync(artifact).sort();
if (JSON.stringify(actual) !== JSON.stringify(expected)) {
  throw new Error(`Unexpected Pages artifact files: ${actual.join(', ')}`);
}
for (const name of expected) {
  if (!fs.statSync(path.join(artifact, name)).isFile()) {
    throw new Error(`Pages artifact entry is not a regular file: ${name}`);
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
console.log('GitHub Pages artifact checks passed: exact public files, canonical project, publishable key only.');
