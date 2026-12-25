const fs = require('node:fs');
const edgePath = 'supabase/functions/validate-product-file/handler.ts';
const entryPath = 'supabase/functions/validate-product-file/index.ts';
const validationPath = 'supabase/functions/validate-product-file/validation.mjs';
const appPath = 'app.js';
const htmlPath = 'index.html';
const draftPath = 'supabase/ops/drafts/product_file_byte_validation_2026-12-22.sql';
const runtimePath = 'supabase/tests/product_file_byte_validation_runtime.sql';
for (const p of [edgePath,entryPath,validationPath,appPath,htmlPath,draftPath,runtimePath]) {
  if (!fs.existsSync(p)) throw new Error('Missing byte-validation asset: '+p);
}
const edge = fs.readFileSync(edgePath,'utf8');
const entry = fs.readFileSync(entryPath,'utf8');
if (!entry.includes('Deno.serve(createHandler(createClient, (key) => Deno.env.get(key)))')) {
  throw new Error('Edge entrypoint must bind the real Supabase client and environment');
}
const validation = fs.readFileSync(validationPath,'utf8');
const app = fs.readFileSync(appPath,'utf8');
const html = fs.readFileSync(htmlPath,'utf8');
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
if (!app.includes("db.functions.invoke('validate-product-file',{body:{product_id:productId}})")) {
  throw new Error('Digital upload must invoke trusted byte validation before it can be accepted');
}
if (!app.includes('const DIGITAL_FILE_UPLOAD_ENABLED = cfg.digitalFileUploadEnabled === true;') || !app.includes('const DIGITAL_FILE_TRANSFER_ENABLED = false;')) {
  throw new Error('Seller uploads must require an explicit boolean deployment opt-in and buyer downloads must remain disabled');
}
const uploadDisabledByDefault = ({}).digitalFileUploadEnabled === true;
const uploadEnabledExplicitly = ({ digitalFileUploadEnabled: true }).digitalFileUploadEnabled === true;
const uploadRejectsStringFlag = ({ digitalFileUploadEnabled: 'true' }).digitalFileUploadEnabled === true;
if (uploadDisabledByDefault || !uploadEnabledExplicitly || uploadRejectsStringFlag) {
  throw new Error('Seller upload flag must default off and accept only an explicit boolean true');
}
if (!app.includes("status:deliveryType==='digital_file'?'draft':'pending_review'")) {
  throw new Error('Digital listings must begin as unpublished drafts');
}
if (!app.includes("update({status:'pending_review',rejection_note:null})")) {
  throw new Error('Digital listings may enter review only after trusted byte validation');
}
if (!app.includes("if(previous.error){say('productMsg'")) {
  throw new Error('Upload must stop when the previous file record cannot be read safely');
}
if (!app.includes(".select('id,status').maybeSingle()") || !app.includes("submission.data?.status!=='pending_review'")) {
  throw new Error('Submission must verify that exactly the intended listing entered pending review');
}
if (app.indexOf('remove([previous.data.object_path])') > app.indexOf("update({status:'pending_review',rejection_note:null})")) {
  throw new Error('Prior object cleanup must occur while the listing is still editable');
}
if (!app.includes("uploadProductFile(data.id,'productFile')") || !app.includes('id="file-')) {
  throw new Error('Seller form and draft retry path must expose the secure upload flow');
}
if (!html.includes('id="productFile"') || !html.includes('value="digital_file">ডিজিটাল ফাইল</option>')) {
  throw new Error('Seller form must expose the draft-only digital product upload option');
}
if (!app.includes("const rollback=previous.data") || !app.includes("db.from('product_files').upsert(previous.data,{onConflict:'product_id'})")) {
  throw new Error('Failed validation must restore the previous product-file metadata');
}
const runtime = fs.readFileSync(runtimePath,'utf8');
const runtimeTagCounts = new Map();
for (const tag of ['$$','$block$']) runtimeTagCounts.set(tag, runtime.split(tag).length - 1);
for (const [tag,count] of runtimeTagCounts) if (count % 2 !== 0) throw new Error('Unbalanced SQL dollar quote in runtime test: ' + tag);
if (/^\s*do \$(?:\s|$)/m.test(runtime)) throw new Error('Malformed single-dollar DO delimiter in runtime test');
if (runtime.includes('end $;') || !runtime.includes('end $block$;') || !runtime.includes('rollback;')) {
  throw new Error('Runtime SQL must close every dollar-quoted block and roll back disposable fixtures');
}
const validationCalls = runtime.split('record_product_file_content_validation(').slice(1);
if (validationCalls.some(part => part.split(');')[0].includes('now()'))) {
  throw new Error('Storage object version evidence must use a UUID, not a timestamp');
}

const requiredEdge = [
  'ALLOWED_ORIGIN', 'Access-Control-Allow-Origin', 'Access-Control-Allow-Methods',
  'req.headers.get("Origin") !== allowedOrigin', 'Content-Type must be application/json',
  'Request body too large',
  'auth.getUser()', 'SUPABASE_SERVICE_ROLE_KEY', 'admin.storage.from(file.bucket_id).download',
  'blob.size !== Number(file.byte_size)', 'admin.schema("storage").from("objects")',
  'after.id !== before.id', 'after.updated_at !== before.updated_at', 'p_storage_object_id: before.id', 'p_storage_object_updated_at: before.updated_at',
  'crypto.subtle.digest("SHA-256", bytes)',
  'detected !== file.mime_type', 'record_product_file_content_validation',
];
for (const x of requiredEdge) if (!edge.includes(x)) throw new Error('Edge validation missing: '+x);
for (const x of [
  'export function sniff(bytes, declared)',
  'bytes.length === 0',
  'ZIP-based office/EPUB containers require archive-entry inspection; fail closed',
  'new TextDecoder("utf-8", { fatal: true })',
]) if (!validation.includes(x)) throw new Error('Byte signature validator missing: '+x);
for (const x of [
  "auth.role() is distinct from 'service_role'",
  'product_file_content_validations', 'storage_object_updated_at timestamptz not null', 'and v.storage_object_updated_at=o.updated_at', 'for update', 'add column if not exists storage_object_updated_at timestamptz',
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
  'Stale Storage object update timestamp accepted',
  'Same-path Storage replacement retained stale validation',
  'Published listing accepted stale validation evidence',
]) if (!runtime.includes(x)) throw new Error('Runtime test missing: '+x);
if (!edge.includes('readBodyBounded(req.body, 1024)') ||
    !validation.includes('export async function readBodyBounded') ||
    !validation.includes('reader.cancel()') || !validation.includes('total > maxBytes') ||
    edge.includes('await req.text()') || !edge.includes('Request body too large\", 413, allowedOrigin')) {
  throw new Error('Edge validator must use the shared streaming reader and cancel oversized request bodies before buffering');
}
const archivePolicyPath = 'supabase/ops/drafts/product_file_archive_acceptance_policy.md';
if (!fs.existsSync(archivePolicyPath)) throw new Error('Missing ZIP archive acceptance policy');
const archivePolicy = fs.readFileSync(archivePolicyPath, 'utf8');
for (const x of [
  'ZIP64', 'encrypted entries', 'path traversal', 'symbolic links',
  'duplicate normalized paths', 'decompression ratio', 'aggregate uncompressed',
  'DOCX', 'XLSX', 'PPTX', 'EPUB', 'external relationships',
  'macro-enabled', 'nested archives', 'malformed or overlapping central directories',
  'No malware-free claim',
]) if (!archivePolicy.includes(x)) throw new Error('Archive acceptance policy missing: '+x);
const allowedBlock = validation.split('export const ALLOWED = new Set([')[1]?.split(']);')[0];
if (typeof allowedBlock !== 'string') throw new Error('Cannot locate trusted MIME allowlist');
for (const forbidden of [
  'application/zip',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/epub+zip',
]) {
  if (allowedBlock.includes(forbidden)) throw new Error('ZIP container format must remain rejected until bounded parsing is implemented: '+forbidden);
}

const uploadStart = app.indexOf('async function uploadProductFile(');
const uploadEnd = app.indexOf('async function validateExistingProductFile(', uploadStart);
if (uploadStart < 0 || uploadEnd <= uploadStart) throw new Error('Cannot locate complete seller upload workflow');
const uploadFlow = app.slice(uploadStart, uploadEnd);
const uploadStages = [
  "if(!DIGITAL_FILE_UPLOAD_ENABLED)",
  "profile?.role!=='seller'||!profile.is_active",
  "db.from('product_files').select('*').eq('product_id',productId).maybeSingle()",
  "db.storage.from('takiya-product-files').upload(path,file,{upsert:false",
  "db.from('product_files').upsert({product_id:productId,object_path:path",
  "db.functions.invoke('validate-product-file',{body:{product_id:productId}})",
  "db.from('products').update({status:'pending_review',rejection_note:null})",
  "submission.data?.status!=='pending_review'",
];
let lastStage = -1;
for (const stage of uploadStages) {
  const position = uploadFlow.indexOf(stage);
  if (position < 0) throw new Error('Seller upload workflow missing required stage: ' + stage);
  if (position <= lastStage) throw new Error('Seller upload workflow stage is out of safe order: ' + stage);
  lastStage = position;
}
for (const forbidden of [
  "db.from('products').update({status:'published'",
  "db.functions.invoke('portpos-payment'",
]) {
  if (uploadFlow.includes(forbidden)) throw new Error('Seller upload workflow must not publish products or initiate payment: ' + forbidden);
}
for (const required of [
  "if(uploadError){",
  "if(metaError){let cleanupError=null;try{const cleanup=await db.storage.from('takiya-product-files').remove([path]);cleanupError=cleanup.error;}",
  "say('productMsg',cleanupError?'ফাইলের নিরাপদ রেকর্ড তৈরি হয়নি এবং অস্থায়ী ফাইল পরিষ্কার হয়নি। Admin সহায়তা প্রয়োজন। '+metaError.message:'ফাইলের নিরাপদ রেকর্ড তৈরি হয়নি: '+metaError.message)",
  "if(validation.error||validation.data?.validated!==true)",
  "const rollback=previous.data",
  "if(rollback.error)",
  "const cleanup=await db.storage.from('takiya-product-files').remove([path])",
  "productFileUploadsInFlight.delete(productId)",
]) {
  if (!uploadFlow.includes(required)) throw new Error('Seller upload failure recovery missing: ' + required);
}
if (!app.includes("const DIGITAL_FILE_UPLOAD_ENABLED = cfg.digitalFileUploadEnabled === true;")) {
  throw new Error('Seller upload must remain explicitly disabled unless config boolean is true');
}
const submitStart = app.indexOf('async function submitProduct(');
const submitEnd = app.indexOf('let adminUsersOffset', submitStart);
const submitFlow = app.slice(submitStart, submitEnd);
for (const required of [
  "deliveryType==='digital_file'&&!DIGITAL_FILE_UPLOAD_ENABLED",
  "status:deliveryType==='digital_file'?'draft':'pending_review'",
  "await uploadProductFile(data.id,'productFile')",
]) {
  if (!submitFlow.includes(required)) throw new Error('Digital product submission is not fail-closed: ' + required);
}
if (!html.includes('id="productFile"') || !html.includes('value="digital_file">ডিজিটাল ফাইল</option>')) {
  throw new Error('Seller product form must expose the digital file input and delivery type');
}

console.log('Trusted product-file byte-validation source contract passed.');
