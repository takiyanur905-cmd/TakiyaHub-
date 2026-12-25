const fs = require('node:fs');
const assert = require('node:assert/strict');

const handlerPath = 'supabase/functions/portpos-payment/index.ts';
const helperPath = 'supabase/functions/portpos-payment/portpos.ts';
const handler = fs.readFileSync(handlerPath, 'utf8');
const helper = fs.readFileSync(helperPath, 'utf8');

const start = handler.indexOf('async function handleIpn(');
const end = handler.indexOf('\nDeno.serve(', start);
assert.notEqual(start, -1, 'PortPos IPN handler must exist');
assert.notEqual(end, -1, 'PortPos IPN handler must have a clear end boundary');
const ipn = handler.slice(start, end);

// The webhook must use the single-transaction RPC. Calling the legacy ledger RPC
// and updating the attempt separately reintroduces a partial-finalization window.
assert.match(ipn, /admin\\.rpc\\(\\s*["']record_verified_portpos_payment["']/,
  'IPN must call the atomic PortPos finalization RPC');
for (const arg of ['p_attempt_id', 'p_invoice_id', 'p_provider_reference', 'p_amount_minor']) {
  assert.match(ipn, new RegExp('\\\\b' + arg + '\\\\s*:'),
    'Atomic finalization must pass ' + arg);
}
assert.doesNotMatch(ipn, /record_verified_order_payment/,
  'IPN must not call the legacy non-atomic payment RPC');
assert.doesNotMatch(ipn, /\\.from\\(["']portpos_payment_attempts["']\\)\\s*\\.update/,
  'IPN must not update the payment attempt outside the atomic RPC');

for (const condition of [
  /data\\?\\.invoice_id\\s*!==\\s*invoiceId/,
  /data\\?\\.reference\\s*!==\\s*reference/,
  /data\\?\\.order\\?\\.status\\s*!==\\s*["']ACCEPTED["']/,
  /data\\?\\.order\\?\\.currency\\s*!==\\s*["']BDT["']/,
  /verifiedAmount\\s*!==\\s*amountMinor/,
]) {
  assert.match(ipn, condition, 'IPN must verify provider invoice, reference, status, currency and amount');
}
assert.match(ipn, /recorded\\.error\\s*\\|\\|\\s*!recorded\\.data/,
  'A failed atomic commit must not be acknowledged as successful');
assert.match(ipn, /response\\(503,/,
  'Uncommitted verified IPNs must return a retryable server error');
assert.match(ipn, /attempt\\.status\\s*===\\s*["']verified["']/,
  'Already-verified notifications must be idempotently acknowledged');

assert.match(helper, /"needs_review"/,
  'Uncertain invoice attempts must remain eligible for server-side reconciliation');

console.log('PortPos atomic IPN source contract passed.');
