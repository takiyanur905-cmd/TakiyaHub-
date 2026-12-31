import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";

const base = process.env.SUPABASE_URL;
const anon = process.env.SUPABASE_ANON_KEY;
const service = process.env.SUPABASE_SERVICE_ROLE_KEY;
const mailpitBase = process.env.MAILPIT_URL || process.env.INBUCKET_URL || "http://127.0.0.1:54324";
if (!base || !anon || !service) throw new Error("Disposable local Supabase URL and keys are required.");

const suffix = randomUUID();
const email = `auth-${suffix}@example.test`;
const password = `Initial-${suffix}-Aa9!`;
const changedPassword = `Changed-${suffix}-Bb8!`;
let userId;

async function api(path, { key = anon, token, method = "GET", body, headers = {} } = {}) {
  const response = await fetch(`${base}${path}`, {
    method,
    headers: {
      apikey: key,
      Authorization: `Bearer ${token || key}`,
      ...(body === undefined ? {} : { "Content-Type": "application/json" }),
      ...headers,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  let data;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  return { response, data, text };
}
async function admin(path, options = {}) {
  const result = await api(path, { ...options, key: service, token: service });
  assert.ok(result.response.ok, `Admin API ${path} failed (${result.response.status}): ${result.text}`);
  return result.data;
}
const mailbox = email.split("@")[0];
async function waitForMessage(label) {
  const deadline = Date.now() + 20000;
  while (Date.now() < deadline) {
    const query = new URLSearchParams({ query: `to:"${email}"`, limit: "50" });
    const listResponse = await fetch(`${mailpitBase}/api/v1/search?${query}`);
    assert.ok(listResponse.ok, `Mailpit search API unavailable: HTTP ${listResponse.status}`);
    const list = await listResponse.json();
    const messages = Array.isArray(list) ? list : (list.messages || []);
    const found = messages.find((message) =>
      String(message.Subject || "").toLowerCase().includes(label.toLowerCase())
    );
    if (found) {
      const detailResponse = await fetch(`${mailpitBase}/api/v1/message/${encodeURIComponent(found.ID)}`);
      assert.ok(detailResponse.ok, `Could not read ${label} email: HTTP ${detailResponse.status}`);
      return await detailResponse.json();
    }
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw new Error(`Timed out waiting for ${label} email in disposable Mailpit mailbox`);
}
function emailContent(message) {
  return [message.Text, message.HTML, message.text, message.html, message.body, message.preview]
    .filter(Boolean).join("\n").replaceAll("&amp;", "&");
}
function extractToken(message, expectedType) {
  const content = emailContent(message);
  const links = content.match(/https?:\/\/[^\s"'<>]+/g) || [];
  for (const raw of links) {
    try {
      const url = new URL(raw.replace(/[),.;]+$/, ""));
      if (url.searchParams.get("type") !== expectedType) continue;
      const token = url.searchParams.get("token");
      const tokenHash = url.searchParams.get("token_hash");
      // Supabase's default ConfirmationURL uses ?token=<stored token hash>.
      // A token_hash link uses the same stored hash under its explicit name.
      // Both must be sent as token_hash to POST /verify; the email+token
      // form is reserved for a user-entered OTP, not the email action URL.
      if (tokenHash) return { token_hash: tokenHash };
      if (token) return { token_hash: token };
    } catch {}
  }
  throw new Error(`Could not extract ${expectedType} verification token from email: ${content.slice(0, 1200)}`);
}
async function verifyEmail(message, type) {
  const verification = extractToken(message, type);
  const result = await api("/auth/v1/verify", {
    method: "POST",
    body: { type, ...verification },
  });
  assert.equal(result.response.status, 200, `${type} email verification failed: ${result.text}`);
  assert.ok(result.data?.access_token && result.data?.refresh_token, `${type} verification did not return a session`);
  return result.data;
}
async function signIn(secret) {
  const result = await api("/auth/v1/token?grant_type=password", {
    method: "POST", body: { email, password: secret },
  });
  return result;
}
try {
  const signup = await api("/auth/v1/signup", {
    method: "POST",
    body: {
      email, password,
      data: { display_name: "Disposable Auth Lifecycle Test" },
      gotrue_meta_security: {},
    },
    headers: { "X-Client-Info": "takiyahub-auth-lifecycle-ci" },
  });
  assert.ok([200, 201].includes(signup.response.status), `Signup failed: ${signup.text}`);
  userId = signup.data?.user?.id || signup.data?.id;
  assert.ok(userId, `Signup did not return a user ID: ${signup.text}`);
  assert.equal(signup.data?.access_token || null, null, "Signup unexpectedly bypassed email confirmation.");

  const beforeConfirm = await signIn(password);
  assert.notEqual(beforeConfirm.response.status, 200, "Unconfirmed account was allowed to log in.");

  const confirmationEmail = await waitForMessage("confirm");
  const confirmed = await verifyEmail(confirmationEmail, "signup");
  assert.equal(confirmed.user?.id || confirmed.user?.sub, userId, "Confirmation session identity mismatch.");

  const profile = await admin(`/rest/v1/profiles?id=eq.${userId}&select=id,display_name,role`);
  assert.equal(profile.length, 1, "Auth trigger did not create exactly one profile.");
  assert.equal(profile[0].display_name, "Disposable Auth Lifecycle Test", "Auth profile metadata was not copied.");
  assert.equal(profile[0].role, "customer", "New Auth user did not receive customer role.");

  const login = await signIn(password);
  assert.equal(login.response.status, 200, `Confirmed user could not log in: ${login.text}`);
  assert.equal(login.data.user.id, userId, "Password login returned a different user.");
  const refreshed = await api("/auth/v1/token?grant_type=refresh_token", {
    method: "POST", body: { refresh_token: login.data.refresh_token },
  });
  assert.equal(refreshed.response.status, 200, `Refresh-token lifecycle failed: ${refreshed.text}`);
  assert.equal(refreshed.data.user.id, userId, "Refresh returned a different user.");

  const recovery = await api("/auth/v1/recover", {
    method: "POST", body: { email, redirect_to: "http://127.0.0.1:3000/" },
  });
  assert.ok([200, 204].includes(recovery.response.status), `Password recovery request failed: ${recovery.text}`);
  const recoveryEmail = await waitForMessage("reset");
  const recovered = await verifyEmail(recoveryEmail, "recovery");
  const update = await api("/auth/v1/user", {
    method: "PUT", token: recovered.access_token, body: { password: changedPassword },
  });
  assert.equal(update.response.status, 200, `Password update after recovery failed: ${update.text}`);

  const oldPassword = await signIn(password);
  assert.notEqual(oldPassword.response.status, 200, "Old password still works after recovery.");
  const newLogin = await signIn(changedPassword);
  assert.equal(newLogin.response.status, 200, `New password did not work after recovery: ${newLogin.text}`);
  assert.equal(newLogin.data.user.id, userId, "Recovered login returned a different user.");

  const logout = await api("/auth/v1/logout?scope=global", {
    method: "POST", token: newLogin.data.access_token,
  });
  assert.ok([200, 204].includes(logout.response.status), `Global logout failed: ${logout.text}`);
  const revokedRefresh = await api("/auth/v1/token?grant_type=refresh_token", {
    method: "POST", body: { refresh_token: newLogin.data.refresh_token },
  });
  assert.notEqual(revokedRefresh.response.status, 200, "Global logout did not revoke the refresh token.");

  console.log("PASS: disposable Supabase Auth API verified email confirmation, unconfirmed-login denial, customer profile trigger, password login, refresh, recovery email, password replacement, and global session revocation.");
} finally {
  if (userId) {
    await api(`/auth/v1/admin/users/${userId}`, {
      method: "DELETE", key: service, token: service,
    }).catch(() => {});
  }
}
