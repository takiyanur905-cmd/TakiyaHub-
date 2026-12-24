#!/usr/bin/env node
/**
 * Hosted Supabase Storage/Auth integration test.
 *
 * SAFETY: Run ONLY against a dedicated disposable Supabase staging project.
 * Creates synthetic Auth users, products, orders and Storage objects, then cleans
 * them up. Never point this at the canonical production project.
 *
 * Required environment:
 *   SUPABASE_URL (must match STAGING_SUPABASE_PROJECT_REF exactly)
 *   STAGING_SUPABASE_PROJECT_REF (20-character disposable project ref)
 *   SUPABASE_ANON_KEY
 *   SUPABASE_SERVICE_ROLE_KEY
 */
import { randomUUID } from 'node:crypto';

const base = (process.env.SUPABASE_URL || '').replace(/\/$/, '');
const stagingProjectRef = process.env.STAGING_SUPABASE_PROJECT_REF || '';
const anonKey = process.env.SUPABASE_ANON_KEY || '';
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY || '';
if (!base || !stagingProjectRef || !anonKey || !serviceKey) {
  console.error('Missing SUPABASE_URL, STAGING_SUPABASE_PROJECT_REF, SUPABASE_ANON_KEY, or SUPABASE_SERVICE_ROLE_KEY.');
  process.exit(2);
}
let target;
try { target = new URL(base); } catch {
  console.error('SUPABASE_URL must be a valid HTTPS project URL.');
  process.exit(2);
}
if (!/^[a-z0-9]{20}$/.test(stagingProjectRef) ||
    target.protocol !== 'https:' ||
    target.origin !== `https://${stagingProjectRef}.supabase.co` ||
    target.pathname !== '/' || target.search || target.hash) {
  console.error('SUPABASE_URL does not exactly match the allowlisted disposable staging project ref.');
  process.exit(2);
}
if (['sgtxegownblxckdxlmbs', 'kqmntqjskwcoxkhcssat'].includes(stagingProjectRef)) {
  console.error('Protected non-staging Supabase project ref is forbidden.');
  process.exit(2);
}

const run = randomUUID();
const password = `TakiyaHub-Test-${randomUUID()}-aA9!`;
const email = role => `storage-${role}-${run}@example.invalid`;
const users = {};
const products = {};
const objects = [];
const orders = [];
const checks = [];
const bytes = new TextEncoder().encode('%PDF-1.4\n% TakiyaHub disposable storage fixture\n%%EOF\n');

function headers(key, token = key, extra = {}) {
  return { apikey: key, Authorization: `Bearer ${token}`, ...extra };
}
async function request(path, { method = 'GET', key = anonKey, token = key, body, headers: extra = {}, expected } = {}) {
  const response = await fetch(`${base}${path}`, {
    method,
    headers: headers(key, token, {
      ...(body === undefined ? {} : { 'Content-Type': 'application/json' }),
      ...extra
    }),
    body: body === undefined ? undefined : JSON.stringify(body)
  });
  const text = await response.text();
  let data;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (expected && !expected.includes(response.status)) {
    throw new Error(`${method} ${path} returned HTTP ${response.status}; expected ${expected.join('/')}. Response: ${String(text).slice(0, 300)}`);
  }
  return { response, data, text };
}
async function admin(path, options = {}) {
  return request(path, { ...options, key: serviceKey, token: serviceKey });
}
async function insert(table, rows) {
  const { data } = await admin(`/rest/v1/${table}`, {
    method: 'POST', body: rows,
    headers: { Prefer: 'return=representation' }, expected: [201]
  });
  return Array.isArray(data) ? data : [data];
}
async function patch(table, filter, body) {
  return admin(`/rest/v1/${table}?${filter}`, { method: 'PATCH', body, expected: [204, 200] });
}
async function createUser(role, accountRole = 'customer') {
  const { data } = await admin('/auth/v1/admin/users', {
    method: 'POST',
    body: { email: email(role), password, email_confirm: true, user_metadata: { display_name: `Storage test ${role}` } },
    expected: [200, 201]
  });
  const id = data?.id || data?.user?.id;
  if (!id) throw new Error(`Auth admin did not return a user id for ${role}`);
  users[role] = { id, email: email(role), accountRole };
  if (accountRole === 'seller') {
    await patch('profiles', `id=eq.${id}`, { role: 'seller', is_active: true });
  }
  const { data: session } = await request('/auth/v1/token?grant_type=password', {
    method: 'POST', body: { email: email(role), password }, expected: [200]
  });
  if (!session?.access_token) throw new Error(`Could not obtain authenticated JWT for ${role}`);
  users[role].token = session.access_token;
}
async function createProduct(role) {
  const id = randomUUID();
  const row = {
    id, seller_id: users[role].id, title: `Storage isolation ${role}`,
    slug: `storage-isolation-${role}-${run}`,
    summary: 'Disposable storage test product',
    description: 'Synthetic fixture used only by the hosted Storage integration test.',
    category: 'test', price_minor: 500, currency: 'BDT',
    delivery_type: 'digital_file', status: 'draft'
  };
  // Register the deterministic fixture ID before the network write so a
  // committed insert followed by a lost response can still be cleaned up.
  products[role] = id;
  await insert('products', row);
  return id;
}
async function storage(method, role, productId, filename, expected) {
  const path = `${productId}/${filename}`;
  const url = `${base}/storage/v1/object/${method === 'GET' ? 'authenticated' : ''}/takiya-product-files/${path}`.replace('/object//', '/object/');
  const token = role ? users[role].token : anonKey;
  const response = await fetch(url, {
    method,
    headers: headers(anonKey, token, {
      ...(method === 'POST' || method === 'PUT' ? { 'Content-Type': 'application/pdf', 'x-upsert': method === 'PUT' ? 'true' : 'false' } : {})
    }),
    body: method === 'POST' || method === 'PUT' ? bytes : undefined
  });
  const body = await response.text();
  if (!expected.includes(response.status)) {
    throw new Error(`Storage ${method} as ${role || 'anonymous'} for ${path}: HTTP ${response.status}; expected ${expected.join('/')}. ${body.slice(0, 250)}`);
  }
  return { status: response.status, body };
}
async function check(name, fn) {
  await fn();
  checks.push(name);
  console.log(`PASS ${name}`);
}
async function cleanup() {
  const failures = [];
  async function attempt(label, action) {
    try {
      await action();
    } catch (error) {
      failures.push(`${label}: ${error?.message || String(error)}`);
    }
  }

  for (const item of objects.reverse()) {
    await attempt(`Storage object cleanup ${item.path}`, () =>
      admin(`/storage/v1/object/${item.bucket}/${item.path}`, { method: 'DELETE', expected: [200, 204, 404] }));
  }
  for (const id of Object.values(products)) {
    await attempt(`Product-file metadata cleanup ${id}`, () =>
      admin(`/rest/v1/product_files?product_id=eq.${id}`, { method: 'DELETE', expected: [204, 200] }));
  }
  for (const id of orders) {
    for (const table of ['payment_records', 'order_items']) {
      await attempt(`${table} cleanup for order ${id}`, () =>
        admin(`/rest/v1/${table}?order_id=eq.${id}`, { method: 'DELETE', expected: [204, 200] }));
    }
    await attempt(`Order cleanup ${id}`, () =>
      admin(`/rest/v1/orders?id=eq.${id}`, { method: 'DELETE', expected: [204, 200] }));
  }
  for (const id of Object.values(products)) {
    await attempt(`Product cleanup ${id}`, () =>
      admin(`/rest/v1/products?id=eq.${id}`, { method: 'DELETE', expected: [204, 200] }));
  }
  for (const user of Object.values(users)) {
    await attempt(`Auth user cleanup ${user.id}`, () =>
      admin(`/auth/v1/admin/users/${user.id}`, { method: 'DELETE', expected: [200, 204] }));
  }

  if (failures.length) {
    throw new Error(`Cleanup incomplete (${failures.length} failure(s)): ${failures.join(' | ')}`);
  }
}

try {
  const project = await request('/auth/v1/health', { expected: [200] });
  if (!project.response.ok) throw new Error('Supabase Auth health check failed');

  await createUser('seller-a', 'seller');
  await createUser('seller-b', 'seller');
  await createUser('customer-a');
  await createUser('customer-b');
  await createProduct('seller-a');
  await createProduct('seller-b');

  const pathA = `${products['seller-a']}/fixture.pdf`;
  const pathB = `${products['seller-b']}/fixture.pdf`;

  await check('Seller A uploads to own private product folder', async () => {
    // Register before upload: a timed-out response may still mean the object was stored.
    objects.push({ bucket: 'takiya-product-files', path: pathA });
    await storage('POST', 'seller-a', products['seller-a'], 'fixture.pdf', [200]);
  });
  await check('Seller A cannot upload into Seller B folder', async () => {
    await storage('POST', 'seller-a', products['seller-b'], 'forged.pdf', [400, 401, 403]);
  });
  await check('Seller B uploads to own private product folder', async () => {
    objects.push({ bucket: 'takiya-product-files', path: pathB });
    await storage('POST', 'seller-b', products['seller-b'], 'fixture.pdf', [200]);
  });
  await check('Seller A cannot download Seller B object', async () => {
    await storage('GET', 'seller-a', products['seller-b'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Seller B cannot overwrite Seller A object', async () => {
    await storage('PUT', 'seller-b', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Seller B cannot delete Seller A object', async () => {
    await storage('DELETE', 'seller-b', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Seller B cannot download Seller A object', async () => {
    await storage('GET', 'seller-b', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Anonymous user cannot download private object', async () => {
    await storage('GET', null, products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Seller A can download own object while active', async () => {
    await storage('GET', 'seller-a', products['seller-a'], 'fixture.pdf', [200]);
  });
  await check('Customer A cannot download without a paid entitlement', async () => {
    await storage('GET', 'customer-a', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Customer B cannot download another customer file', async () => {
    await storage('GET', 'customer-b', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });

  const orderId = randomUUID();
  orders.push(orderId);
  await patch('products', `id=eq.${products['seller-a']}`, { status: 'published', published_at: new Date().toISOString() });
  await insert('product_files', {
    product_id: products['seller-a'], bucket_id: 'takiya-product-files',
    object_path: pathA, original_name: 'fixture.pdf', mime_type: 'application/pdf',
    byte_size: bytes.byteLength, uploaded_by: users['seller-a'].id
  });
  await insert('orders', {
    id: orderId, customer_id: users['customer-a'].id, status: 'paid',
    currency: 'BDT', subtotal_minor: 500, commission_minor: 0, total_minor: 500
  });
  await insert('order_items', {
    order_id: orderId, product_id: products['seller-a'], seller_id: users['seller-a'].id,
    product_title_snapshot: 'Storage isolation seller-a', unit_price_minor: 500,
    quantity: 1, line_total_minor: 500
  });
  await insert('payment_records', {
    order_id: orderId, provider: 'disposable-test', provider_reference: `storage-${run}`,
    amount_minor: 500, currency: 'BDT', status: 'verified'
  });

  await check('Entitled Customer A can download published product', async () => {
    await storage('GET', 'customer-a', products['seller-a'], 'fixture.pdf', [200]);
  });
  await check('Customer B remains denied after Customer A purchase', async () => {
    await storage('GET', 'customer-b', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Customer A entitlement RPC returns only purchased item', async () => {
    const { data } = await request('/rest/v1/rpc/get_entitled_product_file', {
      method: 'POST', token: users['customer-a'].token,
      body: { p_product_id: products['seller-a'] }, expected: [200]
    });
    if (!Array.isArray(data) || data.length !== 1 || data[0].object_path !== pathA) {
      throw new Error('Entitlement RPC did not return the expected purchased file');
    }
  });
  await check('Customer B entitlement RPC denies Customer A item', async () => {
    const result = await request('/rest/v1/rpc/get_entitled_product_file', {
      method: 'POST', token: users['customer-b'].token,
      body: { p_product_id: products['seller-a'] }, expected: [400, 403]
    });
    if (result.response.ok) throw new Error('Unauthorized customer received entitlement metadata');
  });

  await check('Inactive Seller A cannot read previously uploaded object', async () => {
    await patch('profiles', `id=eq.${users['seller-a'].id}`, { is_active: false });
    await storage('GET', 'seller-a', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Paid Customer A retains access after seller deactivation', async () => {
    await storage('GET', 'customer-a', products['seller-a'], 'fixture.pdf', [200]);
  });
  await check('Demoted Seller A cannot read previously uploaded object', async () => {
    await patch('profiles', `id=eq.${users['seller-a'].id}`, { role: 'customer', is_active: true });
    await storage('GET', 'seller-a', products['seller-a'], 'fixture.pdf', [400, 401, 403, 404]);
  });
  await check('Paid Customer A retains access after seller demotion', async () => {
    await storage('GET', 'customer-a', products['seller-a'], 'fixture.pdf', [200]);
  });

  console.log(`Hosted Storage/Auth integration passed: ${checks.length} checks.`);
} catch (error) {
  console.error('Hosted Storage/Auth integration failed:', error?.message || String(error));
  process.exitCode = 1;
} finally {
  try {
    await cleanup();
    console.log('Synthetic fixture cleanup passed.');
  } catch (cleanupError) {
    console.error('Synthetic fixture cleanup failed:', cleanupError?.message || String(cleanupError));
    process.exitCode = 1;
  }
}
