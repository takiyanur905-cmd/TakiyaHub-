const fs = require('node:fs');
const assert = require('node:assert/strict');

const handler = fs.readFileSync('supabase/functions/portpos-payment/index.ts', 'utf8');
const helper = fs.readFileSync('supabase/functions/portpos-payment/portpos.ts', 'utf8');

const start = handler.indexOf('async function handleIpn(');
const end = handler.indexOf('\nDeno.serve(', start);
assert.notEqual(start, -1, 'PortPos IPN handler must exist');
assert.notEqual(end, -1, 'PortPos IPN handler must have a clear end boundary');
const ipn = handler.slice(start, end);

// Keep ledger posting and payment-attempt finalization inside one transaction.
assert.ok(ipn.includes('admin.rpc("record_verified_portpos_payment"') ||
  ipn.includes("admin.rpc('record_verified_portpos_payment'"),
  'IPN must call the atomic PortPos finalization RPC');
for (const arg of ['p_attempt_id:', 'p_invoice_id:', 'p_provider_reference:', 'p_amount_minor:']) {
  assert.ok(ipn.includes(arg), 'Atomic finalization must pass ' + arg);
}
assert.ok(!ipn.includes('record_verified_order_payment'),
  'IPN must not call the legacy non-atomic payment RPC');
assert.ok(!ipn.includes('.from("portpos_payment_attempts")') ||
  !ipn.includes('.from("portpos_payment_attempts").update'),
  'IPN must not update the payment attempt outside the atomic RPC');

for (const condition of [
  'data?.invoice_id !== invoiceId',
  'data?.reference !== reference',
  'data?.order?.status !== "ACCEPTED"',
  'data?.order?.currency !== "BDT"',
  'verifiedAmount !== amountMinor',
  'recorded.error || !recorded.data',
  'response(503, { error: "Verified payment could not be atomically posted; retry IPN" })',
  'attempt.status === "verified"',
]) {
  assert.ok(ipn.includes(condition), 'IPN is missing required guard: ' + condition);
}
assert.ok(helper.includes('"needs_review"'),
  'Uncertain invoice attempts must remain eligible for server-side reconciliation');

console.log('PortPos atomic IPN source contract passed.');
