const fs = require('node:fs');

const migrationPath = 'supabase/migrations/20261221230512_orders_delivery_ledger.sql';
const approvalPath = 'supabase/migrations/20261221230520_storage_object_approval_guard.sql';
const readHardeningPath = 'supabase/migrations/20261223140000_harden_inactive_seller_storage_reads.sql';
const matrixPath = 'docs/DIGITAL_STORAGE_RUNTIME_TEST_MATRIX_2026-12-20.md';
const hostedWorkflowPath = '.github/workflows/hosted-storage-runtime.yml';
const hostedRunnerPath = 'scripts/hosted-storage-runtime.mjs';

for (const file of [migrationPath, approvalPath, readHardeningPath, matrixPath, hostedWorkflowPath, hostedRunnerPath]) {
  if (!fs.existsSync(file)) {
    console.error('Storage contract check: required file missing:', file);
    process.exit(1);
  }
}

const migration = fs.readFileSync(migrationPath, 'utf8');
const approval = fs.readFileSync(approvalPath, 'utf8');
const readHardening = fs.readFileSync(readHardeningPath, 'utf8');
const matrix = fs.readFileSync(matrixPath, 'utf8');
const hostedWorkflow = fs.readFileSync(hostedWorkflowPath, 'utf8');
const hostedRunner = fs.readFileSync(hostedRunnerPath, 'utf8');

function section(source, start, end) {
  const a = source.indexOf(start);
  const b = source.indexOf(end, a + start.length);
  if (a < 0 || b < 0) return '';
  return source.slice(a, b);
}

const readPolicy = section(migration, 'create policy takiyah_private_read', 'drop policy if exists takiyah_private_update');
const uploadPolicy = section(migration, 'create policy takiyah_private_upload', 'drop policy if exists takiyah_private_read');
const updatePolicy = section(migration, 'create policy takiyah_private_update', 'drop policy if exists takiyah_private_delete');
const deletePolicy = section(migration, 'create policy takiyah_private_delete', 'create or replace function public.get_entitled_product_file');
const entitlement = section(migration, 'create or replace function public.get_entitled_product_file', '-- Listing approval');
const readHelper = section(migration, 'create or replace function public.can_read_digital_product_file', 'revoke all on function public.can_read_digital_product_file');

const failures = [];
const dollarQuoteCount = (migration.match(/\$\$/g) || []).length;
if (dollarQuoteCount % 2 !== 0) failures.push('migration has an unbalanced $ function delimiter count');
if (/^as \$$/m.test(migration) || /^end \$;$/m.test(migration)) {
  failures.push('migration contains a malformed single-dollar PL/pgSQL function delimiter');
}

if (!readPolicy.includes("bucket_id='takiya-product-files'")) failures.push('private bucket restriction missing from read policy');
if (!readPolicy.includes('p.seller_id=(select auth.uid())')) failures.push('seller ownership read path missing');
if (!readPolicy.includes('public.is_admin()')) failures.push('admin read path missing');
if (!readHardening.includes("seller_profile.role='seller'") || !readHardening.includes('seller_profile.is_active=true')) {
  failures.push('private product object seller read must require an active approved seller');
}
if (!readHardening.includes('public.can_read_digital_product_file((storage.foldername(name))[1])') ||
    !readHardening.includes('public.can_read_digital_product_file((storage.foldername(name))[1],name)')) {
  failures.push('hardened Storage read policy must preserve both base and refund-aware paid-customer entitlement helpers');
}
if (!readHardening.includes("to_regprocedure('public.can_read_digital_product_file(text,text)')") ||
    !readHardening.includes("to_regprocedure('public.can_read_digital_product_file(text)')")) {
  failures.push('hardened Storage read policy must select the installed entitlement helper signature safely');
}
for (const status of ["'paid'", "'processing'", "'completed'"]) {
  if (!readHelper.includes(status)) failures.push('Storage entitlement helper missing eligible order state ' + status);
  if (!entitlement.includes(status)) failures.push('download entitlement missing eligible order state ' + status);
}
if (!readHelper.includes('o.customer_id=auth.uid()') || !readHelper.includes('p.id=v_product_id')) {
  failures.push('Storage entitlement helper is not tied to authenticated customer and requested product');
}
if (!entitlement.includes('o.customer_id=auth.uid()') || !entitlement.includes('oi.product_id=p_product_id')) {
  failures.push('download RPC is not tied to authenticated customer and requested product');
}
if (!readPolicy.includes('public.can_read_digital_product_file((storage.foldername(name))[1])')) {
  failures.push('Storage buyer read policy must call the scoped current-entitlement helper');
}
for (const [source, label] of [[readHelper, 'Storage entitlement helper'], [entitlement, 'download entitlement RPC']]) {
  for (const phrase of ["join public.payment_records pr", "pr.status='verified'", 'pr.amount_minor=o.total_minor', 'pr.currency=o.currency', "p.status='published'", "p.delivery_type='digital_file'", "seller_profile.role='seller'", 'seller_profile.is_active=true']) {
    if (!source.includes(phrase)) failures.push(label + ' must revalidate ' + phrase);
  }
}
for (const phrase of ['security definer', "set search_path = ''", 'exception when invalid_text_representation', 'revoke all on function public.can_read_digital_product_file(text) from public,anon', 'grant execute on function public.can_read_digital_product_file(text) to authenticated']) {
  if (!migration.toLowerCase().includes(phrase.toLowerCase())) failures.push('scoped Storage entitlement helper missing or unsafe: ' + phrase);
}

if (!uploadPolicy.includes("s.is_active=true") || !updatePolicy.includes("s.is_active=true") || !deletePolicy.includes("s.is_active=true")) {
  failures.push('seller upload/update/delete must require active seller profile');
}
if (!approval.includes('join storage.objects o') || !approval.includes('o.name=f.object_path')) {
  failures.push('listing approval must verify actual Storage object existence');
}
for (const phrase of ['Inactive seller object read', 'Metadata spoofing', 'MIME spoofing', 'Signed URL expiry']) {
  if (!matrix.includes(phrase)) failures.push('runtime test matrix missing: ' + phrase);
}

if (hostedWorkflow.includes("if: ${{ inputs.confirm_disposable_staging") ||
    !hostedWorkflow.includes('Validate explicit disposable-staging confirmation') ||
    !hostedWorkflow.includes('test "$CONFIRM_DISPOSABLE_STAGING" = "DISPOSABLE-STAGING"')) {
  failures.push('hosted Storage workflow must fail (not silently skip) when manual staging confirmation is missing or incorrect');
}
if (!hostedWorkflow.includes('environment: disposable-supabase-staging') ||
    !hostedWorkflow.includes('STAGING_SUPABASE_PROJECT_REF') ||
    !hostedWorkflow.includes('DISPOSABLE-STAGING')) {
  failures.push('hosted Storage workflow must use protected staging environment, explicit project-ref allowlist, and manual confirmation');
}
for (const phrase of ["target.origin !== `https://${stagingProjectRef}.supabase.co`", "target.protocol !== 'https:'", "'sgtxegownblxckdxlmbs'", "'kqmntqjskwcoxkhcssat'"]) {
  if (!hostedRunner.includes(phrase)) failures.push('hosted Storage runner missing project-target safety guard: ' + phrase);
}

const hostedCleanup = section(hostedRunner, 'async function cleanup() {', '\n}\n\ntry {');
if (!hostedCleanup.includes('failures.push') ||
    !hostedCleanup.includes('if (failures.length)') ||
    hostedRunner.includes('catch {}') ||
    !hostedRunner.includes("console.error('Synthetic fixture cleanup failed:") ||
    !hostedRunner.includes('process.exitCode = 1')) {
  failures.push('hosted Storage runner must fail the workflow when synthetic fixture cleanup is incomplete');
}

if (failures.length) {
  console.error('Storage contract check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}

console.log('Storage contract checks passed: seller/admin/buyer read paths, paid entitlement states, active-seller mutations, real-object approval, and runtime risk coverage.');
