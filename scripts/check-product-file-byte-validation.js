const fs = require('node:fs');
const edgePath = 'supabase/functions/validate-product-file/index.ts';
const appPath = 'app.js';
const draftPath = 'supabase/ops/drafts/product_file_byte_validation_2026-12-22.sql';
const runtimePath = 'supabase/tests/product_file_byte_validation_runtime.sql';
for (const p of [edgePath,appPath,draftPath,runtimePath]) {
  if (!fs.existsSync(p)) throw new Error('Missing byte-validation asset: '+p);
}
const edge = fs.readFileSync(edgePath,'utf8');
const app = fs.readFileSync(appPath,'utf8');
const sql = fs.readFileSync(draftPath,'utf8');
const contentTypeGuard = edge.split('\n').find(line => line.includes('Content-Type') && line.includes('application'));
if (!contentTypeGuard || !contentTypeGuard.includes('/^application\\/json(?:\\s*;|$)/i.test')) {
  throw new Error('Edge validation must use the strict JSON Content-Type matcher');
}
const jsonContentType = /^application\/json(?:\s*;|$)/i;
for (const accepted of ['application/json', 'application/json; charset=utf-8']) {
  if (!jsonContentType.test(accepted)) throw new Error('Valid JSON Content-Type rejected: '+accepted);
}
for (const rejected of ['text/plain', 'application/jsonp', 'application/xml']) {
  if (jsonContentType.test(rejected)) throw new Error('Invalid Content-Type accepted: '+rejected);
}
if (edge.includes('"Access-Control-Allow-Origin": "*"') || edge.includes('headers.set("Access-Control-Allow-Origin", "*")')) {
  throw new Error('Wildcard CORS origin is forbidden');
}
if (edge.includes('await req.text()') || !edge.includes('async function readBodyBounded') ||
    !edge.includes('reader.cancel()') || !edge.includes('total > maxBytes')) {
  throw new Error('Edge validator must enforce the request-body limit while streaming, before buffering the full body');
}
if (!app.includes("db.functions.invoke('validate-product-file',{body:{product_id:productId}})")) {
  throw new Error('Digital upload must invoke trusted byte validation before it can be accepted');
}
if (!app.includes("const rollback=previous.data") || !app.includes("db.from('product_files').upsert(previous.data,{onConflict:'product_id'})")) {
  throw new Error('Failed validation must restore the previous product-file metadata');
}
const runtime = fs.readFileSync(runtimePath,'utf8');
const requiredEdge = [
  'ALLOWED_ORIGIN', 'Access-Control-Allow-Origin', 'Access-Control-Allow-Methods',
  'req.headers.get("Origin") !== allowedOrigin', 'Content-Type must be application/json',
  'Request body too large', 'readBodyBounded(req, 1024)', 'reader.read()', 'reader.cancel()',
  'auth.getUser()', 'SUPABASE_SERVICE_ROLE_KEY', 'admin.storage.from(file.bucket_id).download',
  'blob.size !== Number(file.byte_size)', 'admin.schema("storage").from("objects")',
  'after.updated_at !== before.updated_at', 'p_storage_updated_at: before.updated_at',
  'crypto.subtle.digest("SHA-256", bytes)',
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
  'Stale Storage object version accepted',
  'Same-path Storage replacement retained stale validation',
  'Published listing accepted stale validation evidence',
]) if (!runtime.includes(x)) throw new Error('Runtime test missing: '+x);

// ZIP-based office/EPUB formats must remain rejected until a bounded archive
// parser and format-specific content checks are implemented and runtime-tested.
const allowedBlock = edge.match(/const ALLOWED = new Set\(\[([\s\S]*?)\]\);/);
if (!allowedBlock) throw new Error('Cannot locate the trusted MIME allowlist');
for (const forbidden of [
  'application/zip',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/epub+zip',
]) {
  if (allowedBlock[1].includes(forbidden)) {
    throw new Error('ZIP container format must remain fail-closed until archive inspection is complete: '+forbidden);
  }
}
if (!edge.includes('ZIP-based office/EPUB containers require archive-entry inspection; fail closed') ||
    !edge.includes('// ZIP-based office/EPUB containers require archive-entry inspection; fail closed') ||
    !edge.includes('return null;')) {
  throw new Error('Unknown and ZIP-based formats must continue to fail closed');
}
const archivePolicyPath = 'supabase/ops/drafts/product_file_archive_acceptance_policy.md';
if (!fs.existsSync(archivePolicyPath)) throw new Error('Missing ZIP archive acceptance policy');
const archivePolicy = fs.readFileSync(archivePolicyPath,'utf8');
for (const x of [
  'ZIP64', 'encrypted entries', 'path traversal', 'symbolic links',
  'duplicate normalized paths', 'decompression ratio', 'aggregate uncompressed',
  'DOCX', 'XLSX', 'PPTX', 'EPUB', 'external relationships',
  'macro-enabled', 'nested archives', 'malformed or overlapping central directories',
  'No malware-free claim',
]) if (!archivePolicy.includes(x)) throw new Error('Archive acceptance policy missing: '+x);

console.log('Trusted product-file byte-validation source contract passed.');
