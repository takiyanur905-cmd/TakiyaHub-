const fs = require('node:fs');
const edgePath = 'supabase/functions/validate-product-file/index.ts';
const draftPath = 'supabase/ops/drafts/product_file_byte_validation_2026-12-22.sql';
const runtimePath = 'supabase/tests/product_file_byte_validation_runtime.sql';
for (const p of [edgePath,draftPath,runtimePath]) {
  if (!fs.existsSync(p)) throw new Error('Missing byte-validation asset: '+p);
}
const edge = fs.readFileSync(edgePath,'utf8');
const sql = fs.readFileSync(draftPath,'utf8');
const contentTypeGuard = edge.split('\n').find(line => line.includes('Content-Type') && line.includes('application'));
if (!contentTypeGuard || !contentTypeGuard.includes(String.raw\`/^application\/json(?:\s*;|$)/i\`)) {
  throw new Error('Edge validation must use a valid JSON Content-Type matcher');
}
if (!/^application\/json(?:\s*;|$)/i.test('application/json; charset=utf-8')) {
  throw new Error('Internal JSON Content-Type matcher regression');
}
const runtime = fs.readFileSync(runtimePath,'utf8');
const requiredEdge = [
  'ALLOWED_ORIGIN', 'Access-Control-Allow-Origin', 'Access-Control-Allow-Methods',
  'req.headers.get("Origin") !== allowedOrigin', 'Content-Type must be application/json',
  'Request body too large',
  'auth.getUser()', 'SUPABASE_SERVICE_ROLE_KEY', 'admin.storage.from(file.bucket_id).download',
  'blob.size !== Number(file.byte_size)', 'crypto.subtle.digest("SHA-256", bytes)',
  'detected !== file.mime_type', 'record_product_file_content_validation',
  'ZIP-based office/EPUB containers require archive-entry inspection; fail closed',
];
for (const x of requiredEdge) if (!edge.includes(x)) throw new Error('Edge validation missing: '+x);
for (const x of [
  "auth.role() is distinct from 'service_role'",
  'product_file_content_validations',
  'products_require_content_validation',
  'Trusted file-content validation is required before digital listing publication',
  'join storage.objects o',
  'drop policy if exists takiyah_private_update',
  "p.status in ('draft','rejected')",
]) if (!sql.includes(x)) throw new Error('SQL release gate missing: '+x);
for (const x of [
  'Digital listing published without trusted byte validation',
  'Seller changed a submitted Storage object during review',
  'Authenticated user forged trusted content validation',
  'Trusted byte validation passed',
  'Published listing accepted stale validation evidence',
]) if (!runtime.includes(x)) throw new Error('Runtime test missing: '+x);
console.log('Trusted product-file byte-validation source contract passed.');
