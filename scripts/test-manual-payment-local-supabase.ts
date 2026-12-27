const api = Deno.env.get("API_URL")!;
const anon = Deno.env.get("ANON_KEY")!;
const service = Deno.env.get("SERVICE_ROLE_KEY")!;
const origin = "https://marketplace.example";
function assert(ok: unknown, message: string) {
  if (!ok) throw new Error(message);
}
async function jsonResponse(response: Response) {
  const text = await response.text();
  try { return text ? JSON.parse(text) : {}; } catch { return { raw: text }; }
}
async function createUser(label: string) {
  const email = `local-${label}-${crypto.randomUUID()}@example.test`;
  const password = `Local-Only-${crypto.randomUUID()}-Aa9!`;
  const created = await fetch(`${api}/auth/v1/admin/users`, {
    method: "POST",
    headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password, email_confirm: true }),
  });
  const user = await jsonResponse(created);
  assert(created.ok && user.id, `Auth Admin create user failed: ${JSON.stringify(user)}`);
  const signed = await fetch(`${api}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: anon, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  const session = await jsonResponse(signed);
  assert(signed.ok && session.access_token, `Auth password sign-in failed: ${JSON.stringify(session)}`);
  // The real Auth signup trigger creates the profile row; do not seed it manually.
  return { id: user.id as string, token: session.access_token as string };
}
function userHeaders(token: string, extra: Record<string,string> = {}) {
  return { apikey: anon, Authorization: `Bearer ${token}`, ...extra };
}

const a = await createUser("a");
const b = await createUser("b");

// PostgREST must enforce row ownership for real JWTs.
const ownProfile = await fetch(`${api}/rest/v1/profiles?select=id&id=eq.${a.id}`, {
  headers: userHeaders(a.token),
});
const ownRows = await jsonResponse(ownProfile);
assert(ownProfile.ok && ownRows.length === 1 && ownRows[0].id === a.id, "PostgREST did not return the caller's own profile");
const foreignProfile = await fetch(`${api}/rest/v1/profiles?select=id&id=eq.${b.id}`, {
  headers: userHeaders(a.token),
});
const foreignRows = await jsonResponse(foreignProfile);
assert(foreignProfile.ok && foreignRows.length === 0, "PostgREST exposed another user's profile");

// Create a private bucket using the local service-role key, then verify per-user Storage RLS.
const bucket = await fetch(`${api}/storage/v1/bucket`, {
  method: "POST",
  headers: userHeaders(service, { "Content-Type": "application/json" }),
  body: JSON.stringify({ id: "manual-payment-integration", name: "manual-payment-integration", public: false }),
});
assert(bucket.ok, `Storage bucket creation failed: ${await bucket.text()}`);
async function upload(token: string, path: string) {
  return await fetch(`${api}/storage/v1/object/manual-payment-integration/${path}`, {
    method: "POST",
    headers: userHeaders(token, { "Content-Type": "text/plain", "x-upsert": "false" }),
    body: "synthetic-local-test",
  });
}
const ownUpload = await upload(a.token, `${a.id}/proof.txt`);
assert(ownUpload.ok, `Owner Storage upload failed: ${await ownUpload.text()}`);
const foreignUpload = await upload(a.token, `${b.id}/forbidden.txt`);
assert(!foreignUpload.ok, "Storage allowed upload into another user's folder");
const ownDownload = await fetch(`${api}/storage/v1/object/authenticated/manual-payment-integration/${a.id}/proof.txt`, {
  headers: userHeaders(a.token),
});
assert(ownDownload.ok && (await ownDownload.text()) === "synthetic-local-test",
  "Storage owner could not download their private object");
const foreignDownload = await fetch(`${api}/storage/v1/object/authenticated/manual-payment-integration/${a.id}/proof.txt`, {
  headers: userHeaders(b.token),
});
assert(!foreignDownload.ok, "Storage allowed another user to download a private object");

// Exercise the deployed-in-process Edge Runtime against real local Auth + PostgREST.
const edge = await fetch(`${api}/functions/v1/manual-payment`, {
  method: "POST",
  headers: userHeaders(a.token, { Origin: origin, "Content-Type": "application/json" }),
  body: JSON.stringify({ action: "methods" }),
});
const edgeBody = await jsonResponse(edge);
assert(edge.ok && Array.isArray(edgeBody.methods) && edgeBody.methods.length === 0,
  `Manual Payment Edge Function local Auth/REST integration failed: ${JSON.stringify(edgeBody)}`);

const customerAdminAction = await fetch(`${api}/functions/v1/manual-payment`, {
  method: "POST",
  headers: userHeaders(a.token, { Origin: origin, "Content-Type": "application/json" }),
  body: JSON.stringify({ action: "pending_configs" }),
});
const customerAdminBody = await jsonResponse(customerAdminAction);
assert(customerAdminAction.status === 403 && customerAdminBody.error === "Admin access required",
  "Local Edge Function did not deny Admin-only action to a real customer JWT");

const foreignOrigin = await fetch(`${api}/functions/v1/manual-payment`, {
  method: "POST",
  headers: userHeaders(a.token, { Origin: "https://attacker.example", "Content-Type": "application/json" }),
  body: JSON.stringify({ action: "methods" }),
});
assert(foreignOrigin.status === 403, "Local Edge Function accepted a foreign browser Origin");

const invalidJwt = await fetch(`${api}/functions/v1/manual-payment`, {
  method: "POST",
  headers: userHeaders("invalid-local-jwt", { Origin: origin, "Content-Type": "application/json" }),
  body: JSON.stringify({ action: "methods" }),
});
assert(invalidJwt.status === 401, "Local Edge Function accepted an invalid JWT");

console.log("PASS: real customer JWT denied Admin-only Edge Function action");
console.log("PASS: foreign Origin and invalid JWT rejected by local Edge Function");

console.log("PASS: local Auth admin-create + password sign-in for two synthetic users");
console.log("PASS: PostgREST profile row-level ownership (own row visible, foreign row hidden)");
console.log("PASS: private Storage bucket upload/read ownership and cross-user denial");
console.log("PASS: Manual Payment Edge Function verified real local JWT and queried real local PostgREST");
