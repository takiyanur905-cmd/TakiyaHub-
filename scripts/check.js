const fs = require('node:fs');
const html = fs.readFileSync('index.html','utf8');
const js = fs.readFileSync('app.js','utf8');
const htmlIds = new Set([...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]));
const usedIds = new Set([...js.matchAll(/\$\('([^']+)'\)/g)].map(m=>m[1]));
const missing = [...usedIds].filter(id=>!htmlIds.has(id));
if (missing.length) {
  console.error('Missing DOM IDs referenced by app.js:', missing.join(', '));
  process.exit(1);
}
if (!html.includes('./config.js') || !html.includes('./app.js')) {
  console.error('Frontend script references are missing.');
  process.exit(1);
}
console.log('Static checks passed: app.js DOM references resolve and frontend scripts are linked.');
