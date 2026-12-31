import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";

const base = process.env.SUPABASE_URL;
const anon = process.env.SUPABASE_ANON_KEY;
const service = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!base || !anon || !service) throw new Error("Local Supabase URL and keys are required.");

const bucket = "takiya-product-files";
const suffix = randomUUID();
const users = [];
const products = [];
const paths = [];
const pdf = Buffer.from("%PDF-1.7\\nTakiyaHub Storage API integration test\\n", "utf8");

async function request(path, { key = anon, token, method = "GET", body, headers = {} } = {}) {
  const response = await fetch(`${base}${path}`, {
    method,
    headers: {
      apikey: key,
      ...(token ? { Authorization: `Bearer ${token}` } : { Authorization: `Bearer ${key}` }),
      ...(body && !Buffer.isBuffer(body) ? { "Content-Type": "application/json" } : {}),
      ...headers,
    },
    body: body === undefined ? undefined : Buffer.isBuffer(body) ? body : JSON.stringify(body),
  });
  const text = await response.text();
  let data;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  return { response, data, text };
}
async function admin(path, options = {}) {
  const result = await request(path, { ...options, key: service, token: service });
  if (!result.response.ok) throw new Error(`Admin API ${path} failed (${result.response.status}): ${result.text}`);
  return result.data;
}
async function createUser(label, makeSeller = false) {
  const email = `storage-${label}-${suffix}@example.test`;
  const password = `Test-${suffix}-Aa9!`;
  const created = await admin("/auth/v1/admin/users", {
    method: "POST", body: { email, password, email_confirm: true, user_metadata: { display_name: label } },
  });
  users.push(created.id);
  if (makeSeller) {
    await admin(`/rest/v1/profiles?id=eq.${created.id}`, {
      method: "PATCH", headers: { Prefer: "return=minimal" }, body: { role: "seller", is_active: true },
    });
  }
  const login = await request("/auth/v1/token?grant_type=password", {
    method: "POST", body: { email, password },
  });
  assert.equal(login.response.status, 200, `Could not sign in test user ${label}: ${login.text}`);
  return { id: created.id, token: login.data.access_token };
}
async function createProduct(seller, label) {
  const id = randomUUID();
  const result = await admin("/rest/v1/products", {
    method: "POST",
    headers: { Prefer: "return=representation" },
    body: {
      id, seller_id: seller.id, title: `Storage API ${label} ${suffix}`,
      slug: `storage-api-${label}-${suffix}`, summary: "Disposable Storage API test",
      description: "Disposable test product; never published.",
      category: "test", price_minor: 2000, currency: "BDT",
      delivery_type: "digital_file", status: "draft",
    },
  });
  assert.ok(Array.isArray(result) ? result.length === 1 : result?.id, "Test product insert returned no row");
  products.push(id);
  return id;
}
async function upload(user, productId, filename, bytes = pdf, contentType = "application/pdf", upsert = false) {
  const path = `${productId}/${filename}`;
  paths.push(path);
  return request(`/storage/v1/object/${bucket}/${path.split("/").map(encodeURIComponent).join("/")}`, {
    method: "POST", token: user.token, body: bytes,
    headers: { "Content-Type": contentType, ...(upsert ? { "x-upsert": "true" } : {}) },
  });
}
try {
  const sellerA = await createUser("seller-a", true);
  const sellerB = await createUser("seller-b", true);
  const buyer = await createUser("buyer");
  // The Auth trigger creates a normal non-seller customer profile for the buyer.
  const productA = await createProduct(sellerA, "a");
  const productB = await createProduct(sellerB, "b");

  const own = await upload(sellerA, productA, "owned.pdf");
  assert.equal(own.response.status, 200, `Seller cannot upload to own draft: ${own.text}`);
  // A submitted listing must reject both a new object and deletion of its
  // previously uploaded object. Storage's DELETE API may return 200 with an
  // empty array when RLS hides the target row, so verify object persistence
  // rather than assuming a 4xx response is required.
  await admin(`/rest/v1/products?id=eq.${productA}`, {
    method: "PATCH", headers: { Prefer: "return=minimal" }, body: { status: "pending_review" },
  });
  const lateUpload = await upload(sellerA, productA, "late-after-submit.pdf");
  assert.ok([400, 403].includes(lateUpload.response.status),
    `Submitted listing unexpectedly accepted a new Storage object: ${lateUpload.response.status} ${lateUpload.text}`);
  const submittedDelete = await request(`/storage/v1/object/${bucket}`, {
    method: "DELETE", token: sellerA.token, body: { prefixes: [`${productA}/owned.pdf`] },
  });
  assert.ok([200, 400, 403].includes(submittedDelete.response.status),
    `Submitted listing delete request failed unexpectedly: ${submittedDelete.response.status} ${submittedDelete.text}`);
  const objectAfterSubmittedDelete = await request(`/storage/v1/object/${bucket}/${productA}/owned.pdf`, {
    token: sellerA.token,
  });
  assert.equal(objectAfterSubmittedDelete.response.status, 200,
    `Submitted listing object was deleted despite the Storage DELETE policy: ${objectAfterSubmittedDelete.response.status} ${objectAfterSubmittedDelete.text}`);
  await admin(`/rest/v1/products?id=eq.${productA}`, {
    method: "PATCH", headers: { Prefer: "return=minimal" }, body: { status: "draft" },
  });
  const ownObjectListing = await request(`/storage/v1/object/list/${bucket}`, {
    method: "POST", token: sellerA.token, body: { prefix: productA, limit: 20, offset: 0 },
  });
  assert.equal(ownObjectListing.response.status, 200, `Seller cannot list own files: ${ownObjectListing.text}`);
  assert.ok(Array.isArray(ownObjectListing.data) && ownObjectListing.data.some((item) => item.name === "owned.pdf"), `Seller own file is missing from Storage listing: ${ownObjectListing.text}`);
  const ownObjectRead = await request(`/storage/v1/object/${bucket}/${productA}/owned.pdf`, { token: sellerA.token });
  assert.equal(ownObjectRead.response.status, 200, `Seller cannot read own private draft file: ${ownObjectRead.text}`);

  const cross = await upload(sellerA, productB, "cross-owner.pdf");
  assert.ok([400, 403].includes(cross.response.status), `Cross-seller upload unexpectedly allowed: ${cross.response.status} ${cross.text}`);

  const buyerUpload = await upload(buyer, productA, "buyer.pdf");
  assert.ok([400, 403].includes(buyerUpload.response.status), `Non-seller upload unexpectedly allowed: ${buyerUpload.response.status} ${buyerUpload.response.text}`);

  const anonymous = await request(`/storage/v1/object/${bucket}/${productA}/anonymous.pdf`, {
    method: "POST", body: pdf, headers: { "Content-Type": "application/pdf" },
  });
  assert.ok([400, 401, 403].includes(anonymous.response.status), `Anonymous upload unexpectedly allowed: ${anonymous.response.status} ${anonymous.text}`);

  const readByOtherSeller = await request(`/storage/v1/object/${bucket}/${productA}/owned.pdf`, {
    token: sellerB.token,
  });
  assert.ok([400, 403, 404].includes(readByOtherSeller.response.status), `Other seller read private object: ${readByOtherSeller.response.status}`);

  const readByBuyer = await request(`/storage/v1/object/${bucket}/${productA}/owned.pdf`, {
    token: buyer.token,
  });
  assert.ok([400, 403, 404].includes(readByBuyer.response.status), `Unentitled buyer read private object: ${readByBuyer.response.status}`);

  const spoofedMime = await upload(sellerA, productA, "spoofed.exe", Buffer.from("not a PDF"), "application/x-msdownload");
  assert.ok([400, 415].includes(spoofedMime.response.status), `Disallowed MIME upload unexpectedly allowed: ${spoofedMime.response.status} ${spoofedMime.text}`);

  const replacementBytes = Buffer.from("%PDF-1.7\\nreplacement\\n");
  const replacement = await upload(sellerA, productA, "replacement.pdf", replacementBytes, "application/pdf");
  assert.equal(replacement.response.status, 200, `Owner cannot upload a replacement file under a new immutable path: ${replacement.text}`);

  const remove = await request(`/storage/v1/object/${bucket}`, {
    method: "DELETE", token: sellerA.token, body: { prefixes: [`${productA}/owned.pdf`, `${productA}/replacement.pdf`] },
  });
  assert.equal(remove.response.status, 200, `Owner cannot delete own draft object: ${remove.text}`);

  const afterDelete = await request(`/storage/v1/object/${bucket}/${productA}/owned.pdf`, { token: sellerA.token });
  assert.ok([400, 404].includes(afterDelete.response.status), "Deleted object is still readable");

  // Once a seller submits a digital listing, Storage INSERT must fail closed.
  await admin(`/rest/v1/products?id=eq.${productA}`, {
    method: "PATCH", headers: { Prefer: "return=minimal" }, body: { status: "pending_review" },
  });
  const submittedUpload = await upload(sellerA, productA, "submitted-orphan.pdf");
  assert.ok([400, 403].includes(submittedUpload.response.status),
    `Seller uploaded a new object after submitting the listing: ${submittedUpload.response.status} ${submittedUpload.text}`);

  console.log("PASS: real Supabase Storage API accepted owner draft upload/update/delete, denied post-submission uploads and deletion, and denied cross-seller, buyer, anonymous, and private-object reads.");
} finally {
  // Best-effort cleanup in the disposable local stack only.
  for (const productId of products) {
    await request(`/storage/v1/object/${bucket}`, {
      method: "DELETE", key: service, token: service,
      body: { prefixes: [`${productId}/`] },
    }).catch(() => {});
  }
  if (products.length) {
    await request(`/rest/v1/products?id=in.(${products.join(",")})`, {
      method: "DELETE", key: service, token: service,
    }).catch(() => {});
  }
  for (const id of users) {
    await request(`/auth/v1/admin/users/${id}`, {
      method: "DELETE", key: service, token: service,
    }).catch(() => {});
  }
}
