const fs = require('node:fs');
const path = require('node:path');

const roots = ['supabase/migrations', 'supabase/ops/drafts', 'supabase/tests'];
const files = [];
for (const root of roots) {
  if (!fs.existsSync(root)) continue;
  for (const name of fs.readdirSync(root)) {
    const full = path.join(root, name);
    if (fs.statSync(full).isFile() && name.endsWith('.sql')) files.push(full);
  }
}

let failed = false;
for (const file of files) {
  const sql = fs.readFileSync(file, 'utf8');
  const counts = new Map();
  for (const match of sql.matchAll(/\$[A-Za-z_0-9]*\$/g)) {
    counts.set(match[0], (counts.get(match[0]) || 0) + 1);
  }
  const unbalanced = [...counts].filter(([, count]) => count % 2 !== 0);
  const malformed = [...sql.matchAll(/^\s*as\s+\$(?!\$|[A-Za-z_0-9]+\$)\s*$/gm)];
  const malformedDo = [...sql.matchAll(/^\s*do\s+\$(?!\$|[A-Za-z_0-9]+\$)/gim)];
  if (unbalanced.length || malformed.length || malformedDo.length) {
    failed = true;
    console.error('SQL dollar-quote check failed:', file);
    for (const [tag, count] of unbalanced) console.error('  Unbalanced delimiter', tag, 'count:', count);
    for (const match of malformed) console.error('  Malformed AS dollar delimiter near line', sql.slice(0, match.index).split('\n').length);
    for (const match of malformedDo) console.error('  Malformed DO dollar delimiter near line', sql.slice(0, match.index).split('\n').length);
  }
}

if (failed) process.exit(1);
console.log(`SQL dollar-quote delimiters balanced in ${files.length} migration/draft/test files.`);
