const fs = require('node:fs');
const path = require('node:path');
const artifact = path.resolve('_site');
const expectedEntries = [
  'about.html', 'affiliate.html', 'app.js', 'config.js', 'contact.html', 'editorial-policy.html',
  'guides', 'index.html', 'navigation.js', 'phase3.js', 'privacy.html', 'sponsored.html', 'terms.html',
];
const expectedGuides = [
  'choosing-a-service-provider.html',
  'classified-listing-safety.html',
  'safe-digital-product-buying.html',
];
const actual = fs.readdirSync(artifact).sort();
if (JSON.stringify(actual) !== JSON.stringify(expectedEntries)) {
  throw new Error(`Unexpected Pages artifact entries: ${actual.join(', ')}`);
}
for (const name of expectedEntries.filter(x => x !== 'guides')) {
  if (!fs.statSync(path.join(artifact, name)).isFile()) {
    throw new Error(`Pages artifact entry is not a regular file: ${name}`);
  }
}
if (!fs.statSync(path.join(artifact, 'guides')).isDirectory()) {
  throw new Error('Pages artifact guides entry is not a directory');
}
const actualGuides = fs.readdirSync(path.join(artifact, 'guides')).sort();
if (JSON.stringify(actualGuides) !== JSON.stringify(expectedGuides)) {
  throw new Error(`Unexpected public guide files: ${actualGuides.join(', ')}`);
}
for (const name of expectedGuides) {
  if (!fs.statSync(path.join(artifact, 'guides', name)).isFile()) {
    throw new Error(`Guide is not a regular file: ${name}`);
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
const index = fs.readFileSync(path.join(artifact, 'index.html'), 'utf8');
const navigation = fs.readFileSync(path.join(artifact, 'navigation.js'), 'utf8');
if (!index.includes('href="#guides"') || !navigation.includes("'guides'")) {
  throw new Error('Original guides must be linked and registered as a public route');
}
for (const page of ['about.html','affiliate.html','privacy.html','sponsored.html','terms.html','contact.html','editorial-policy.html']) {
  if (!index.includes(page)) throw new Error('Main site footer is missing public policy link: '+page);
}
const privacy = fs.readFileSync(path.join(artifact, 'privacy.html'), 'utf8');
if (!privacy.includes('বর্তমানে TakiyaHub-এ Google AdSense') || !privacy.includes('[যোগাযোগের ইমেইল]')) {
  throw new Error('Privacy page must disclose current ad-disabled state and retain the owner contact placeholder');
}
console.log('GitHub Pages artifact checks passed: exact public app, policy pages, original guides, canonical project and publishable key only.');
