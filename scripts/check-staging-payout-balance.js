const fs = require('node:fs');

const payoutDraft = fs.readFileSync(
  'supabase/ops/drafts/staging_payout_maker_checker_2026-12-21.sql',
  'utf8'
);
const runtime = fs.readFileSync(
  'supabase/tests/staging_payout_maker_checker_runtime.sql',
  'utf8'
);
const concurrency = fs.readFileSync(
  'scripts/test-staging-payout-concurrency.sh',
  'utf8'
);
const fixture = fs.readFileSync(
  'supabase/tests/staging_payout_maker_checker_fixture.sql',
  'utf8'
);
const paymentDraft = fs.readFileSync(
  'supabase/ops/drafts/staging_payment_earning_recognition_2026-12-21.sql',
  'utf8'
);
const paymentRuntime = fs.readFileSync(
  'supabase/tests/staging_payment_earning_runtime.sql',
  'utf8'
);
const failures = [];

function requireMatch(source, pattern, message) {
  if (!pattern.test(source)) failures.push(message);
}

// The seller payable row lock must happen before reading its balance.
const sellerLookupAt = payoutDraft.indexOf('where owner_user_id=v.seller_id and account_type=\'liability\'');
const sellerLockAt = payoutDraft.indexOf('for update;', sellerLookupAt);
const balanceAt = payoutDraft.indexOf('sum(credit_paisa - debit_paisa)');
const guardAt = payoutDraft.indexOf("raise exception 'seller payable balance is insufficient'");
if (!(sellerLookupAt >= 0 && sellerLockAt > sellerLookupAt && balanceAt > sellerLockAt && guardAt > balanceAt)) {
  failures.push('payout must lock the seller liability account, read its balance, then reject insufficient funds');
}
requireMatch(payoutDraft, /where owner_user_id=v\.seller_id and account_type='liability'[\s\S]*?for update;/,
  'seller-specific liability row lock missing');
requireMatch(payoutDraft, /v_available_paisa < v\.amount_paisa/,
  'payout amount is not compared with available seller payable');
requireMatch(runtime, /No seller earnings have been posted yet[\s\S]*?seller payable balance is insufficient/,
  'zero-earned-balance rejection runtime test missing');
requireMatch(runtime, /seller payable should remain 2,000 paisa/,
  'overspend regression must assert remaining liability balance');
requireMatch(concurrency, /test-payout-race-0001',1000/,
  'concurrency race amount must fit the 2,000-paisa balance left by the preceding runtime test');
requireMatch(concurrency, /payable_balance.*1000/,
  'concurrency race must assert exact remaining seller payable');
requireMatch(fixture, /seller-payable:00000000-0000-0000-0000-000000000001[\\s\\S]*?'liability'/,
  'disposable fixture must include a seller-specific liability account');

requireMatch(paymentDraft, /create or replace function public\\.admin_review_payment/i,
  'Staging payment approval override missing');
requireMatch(paymentDraft, /seller-earning:/,
  'payment approval must post one idempotent seller earning journal');
requireMatch(paymentDraft, /account_type='liability'[\\s\\S]*?for update/i,
  'payment approval must validate and lock the seller payable account');
requireMatch(paymentRuntime, /seller payable should increase to 2,000 paisa/,
  'payment earning runtime balance assertion missing');
requireMatch(paymentRuntime, /payment amount mismatch was approved/,
  'payment amount mismatch fail-closed test missing');

if (failures.length) {
  console.error('Staging payout balance contract failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Staging payment earning, payout balance, and concurrency source contract passed. This is not a PostgreSQL runtime test.');
