const fs = require('node:fs');

const app = fs.readFileSync('app.js', 'utf8');
const failures = [];
if (!/const PAYOUT_SETTLEMENT_ENABLED = false;/.test(app)) {
  failures.push('payout settlement feature flag must remain disabled until database maker-checker release gate passes');
}
if (!app.includes('if(action===\'mark_paid\'&&!PAYOUT_SETTLEMENT_ENABLED)')) {
  failures.push('payout settlement RPC click handler must fail closed when feature flag is disabled');
}
if (!app.includes('দুই-ব্যক্তির অনুমোদন ব্যবস্থা সক্রিয় ও যাচাই না হওয়া পর্যন্ত পেমেন্ট সম্পন্ন রেকর্ড বন্ধ আছে।')) {
  failures.push('admin UI must explain why settlement recording is disabled');
}
if (/data-action="mark_paid"/.test(app) && !app.includes('PAYOUT_SETTLEMENT_ENABLED?')) {
  failures.push('mark-paid action must be conditionally rendered behind the disabled feature flag');
}
if (!app.includes("select('id,amount_minor,status,admin_note,transfer_reference,reviewed_at,paid_at,created_at')") ||
    !app.includes('x.transfer_reference') || !app.includes('x.reviewed_at') || !app.includes('x.paid_at')) {
  failures.push('seller payout history must show the external transfer reference and review/paid timestamps when available');
}

if (!app.includes("payable.data?.find(x=>x.currency==='BDT')?.accrued_payable_minor") ||
    !app.includes('খোলা পেআউট অনুরোধ বাদ দিয়ে নতুন অনুরোধের সীমা সার্ভার যাচাই করবে')) {
  failures.push('seller payable UI must explicitly display BDT and explain that open payout reservations are enforced server-side');
}

if (failures.length) {
  console.error('Payout UI settlement guard failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Payout UI settlement guard passed. Settlement remains disabled pending database maker-checker release approval.');
