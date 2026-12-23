const fs = require('node:fs');
const path = require('node:path');
const artifact = path.resolve('_site');
const expected = ['account.html', 'admin.html', 'app.js', 'config.js', 'help.html', 'index.html', 'products.html', 'seller.html'];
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

const routePages = {
  'index.html': 'home',
  'products.html': 'products',
  'seller.html': 'seller',
  'account.html': 'account',
  'help.html': 'help',
  'admin.html': 'admin'
};
for (const [file, route] of Object.entries(routePages)) {
  const page = fs.readFileSync(path.join(artifact, file), 'utf8');
  if (!page.includes(`<body data-page="${route}">`)) {
    throw new Error(`Incorrect or missing route marker in ${file}`);
  }
  if (!page.includes('./app.js') || !page.includes('./config.js')) {
    throw new Error(`Shared application scripts are missing from ${file}`);
  }
  for (const [target, label] of Object.entries({
    'products.html': 'পণ্য',
    'seller.html': 'বিক্রেতা',
    'account.html': 'অ্যাকাউন্ট',
    'help.html': 'সহায়তা'
  })) {
    if (!page.includes(`href="./${target}"`) || !page.includes(label)) {
      throw new Error(`Shared navigation is incomplete in ${file}: ${target}`);
    }
  }
}
console.log('GitHub Pages artifact checks passed: six focused routes, shared navigation/scripts, canonical project, publishable key only.');

