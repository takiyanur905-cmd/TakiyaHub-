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

const zipFeatureGate = edge.indexOf('if (archiveKind && Deno.env.get("ENABLE_BOUNDED_ZIP_VALIDATION") !== "true")');
const zipMetadataGuard = edge.indexOf('if (archiveKind && Number(file.byte_size) > MAX_ZIP_BYTES)');
const storageDownload = edge.indexOf('admin.storage.from(file.bucket_id).download(file.object_path)');
if (zipFeatureGate < 0 || storageDownload < 0 || zipFeatureGate > storageDownload) {
  throw new Error('Disabled ZIP validation must reject before any Storage download');
}
if (zipMetadataGuard < 0 || zipMetadataGuard > storageDownload) {
  throw new Error('Oversized ZIP files must be rejected from trusted metadata before Storage download');
}

// ZIP package support is integrated but remains explicitly disabled until
// Edge runtime adversarial evidence is available.
for (const x of [
  'import { inspectZipContainer } from "../_shared/bounded-zip-inspector.mjs";',
  'await inspectZipContainer(bytes, archiveKind, {',
  'maxArchiveBytes: 20 * 1024 * 1024',
  'maxEntries: 128',
  'maxEntryBytes: 8 * 1024 * 1024',
  'maxTotalBytes: 20 * 1024 * 1024',
  'maxCompressionRatio: 50',
  'const MAX_ZIP_BYTES = 20 * 1024 * 1024;',
  'if (archiveKind && Number(file.byte_size) > MAX_ZIP_BYTES)',
  'blob.size > (archiveKind ? MAX_ZIP_BYTES : MAX_BYTES)',
  'Deno.env.get("ENABLE_BOUNDED_ZIP_VALIDATION") !== "true"',
  '"application/vnd.openxmlformats-officedocument.wordprocessingml.document"',
  '"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"',
  '"application/vnd.openxmlformats-officedocument.presentationml.presentation"',
  '"application/epub+zip"',
]) if (!edge.includes(x)) throw new Error('Edge ZIP integration missing: '+x);
if (!edge.includes('ZIP package validation is not enabled pending Edge runtime security evidence')) {
  throw new Error('ZIP formats must remain disabled until Edge runtime evidence is complete');
}
const parserPath = 'supabase/functions/_shared/bounded-zip-inspector.mjs';
if (!fs.existsSync(parserPath)) throw new Error('Missing deployable shared ZIP inspector');
const parser = fs.readFileSync(parserPath,'utf8');
if (!parser.includes('export async function inspectZipContainer') ||
    !parser.includes('maxArchiveBytes: 50 * 1024 * 1024')) {
  throw new Error('Shared ZIP inspector export or hard archive limit is missing');
}
if (!parser.includes('const namePattern = /[A-Za-z_][A-Za-z0-9_.:-]*/y;') ||
    parser.includes('namePattern.exec(xml.slice(i))')) {
  throw new Error('XML name scanner must avoid copying the remaining XML for every token');
}
if (edge.includes('await inspectZipContainer(bytes, archiveKind, {\\\\n')) {
  throw new Error('Edge ZIP parser invocation contains a literal escaped newline');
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
