const baseUrl = process.env.SUPABASE_LOCAL_API_URL;
const anonKey = process.env.SUPABASE_ANON_KEY;
const schedulerSecret = process.env.ACCOUNT_DELETION_SCHEDULER_SECRET;

if (!baseUrl || !anonKey || !schedulerSecret) {
  throw new Error("Local Supabase integration-test environment is incomplete");
}

const endpoint = `${(baseUrl.endsWith("/") ? baseUrl.slice(0, -1) : baseUrl)}/functions/v1/scheduled-account-deletion`;
const request = (method, options = {}) => {
  const headers = { apikey: anonKey };
  if (options.authorization) headers.Authorization = options.authorization;
  if (options.origin) headers.Origin = options.origin;
  return fetch(endpoint, {
    method,
    headers,
    ...(options.body === undefined ? {} : { body: options.body }),
  });
};

const expectStatus = async (label, response, expected) => {
  if (response.status !== expected) {
    const body = await response.text();
    throw new Error(`${label}: expected HTTP ${expected}, received ${response.status}: ${body.slice(0, 300)}`);
  }
};

await expectStatus("GET is rejected", await request("GET"), 405);
await expectStatus(
  "Browser-origin request is rejected",
  await request("POST", {
    authorization: `Bearer ${schedulerSecret}`,
    origin: "https://untrusted.example",
  }),
  403,
);
await expectStatus(
  "Request body is rejected",
  await request("POST", {
    authorization: `Bearer ${schedulerSecret}`,
    body: "not-empty",
  }),
  400,
);
await expectStatus(
  "Missing scheduler secret is rejected",
  await request("POST"),
  401,
);
await expectStatus(
  "Incorrect scheduler secret is rejected",
  await request("POST", { authorization: "Bearer wrong-secret" }),
  401,
);

const accepted = await request("POST", {
  authorization: `Bearer ${schedulerSecret}`,
});
await expectStatus("Valid empty-queue invocation succeeds", accepted, 200);
const payload = await accepted.json();
if (
  payload.success !== true ||
  payload.completed !== 0 ||
  payload.failed !== 0 ||
  payload.skipped !== 0 ||
  payload.batchSize !== 0
) {
  throw new Error(`Expected a successful empty-queue result; received ${JSON.stringify(payload)}`);
}

process.stdout.write("Local scheduled account-deletion Edge Function integration checks passed\\n");
