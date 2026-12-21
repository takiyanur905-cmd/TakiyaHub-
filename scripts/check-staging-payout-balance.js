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
const refundDraft = fs.readFileSync(
  'supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql',
  'utf8'
);
const refundRuntime = fs.readFileSync(
  'supabase/tests/staging_refund_completion_delta_runtime.sql',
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
requireMatch(runtime, /No seller earnings have been posted in this payout fixture yet[\s\S]*?seller payable balance is insufficient/,
  'insufficient-balance-after-refund runtime test missing');
requireMatch(runtime, /seller payable should remain 2,000 paisa/,
  'overspend regression must assert remaining liability balance');
requireMatch(concurrency, /test-payout-race-0001',1500/,
  'concurrency race must create two distinct 1,500-paisa payouts against 2,000 available');
requireMatch(concurrency, /payable_balance.*500/,
  'distinct-payout race must assert exact remaining 500-paisa seller payable');
requireMatch(fixture, /seller-payable:00000000-0000-0000-0000-000000000001[\s\S]*?'liability'/,
  'disposable fixture must include a seller-specific liability account');

requireMatch(paymentDraft, /create or replace function public\.admin_review_payment/i,
  'Staging payment approval override missing');
requireMatch(paymentDraft, /account_code='seller_commission_reversal'[\s\S]*?debit_paisa/,
  'seller earnings must debit the commission expense account');
requireMatch(refundDraft, /where owner_user_id=v_comm.seller_id[\s\S]*?for update/i,
  'refund reversal must lock the same seller payable account');
requireMatch(refundDraft, /v_seller_available-v_seller_reserved < v_reverse_delta/,
  'refund reversal must preserve already-reserved payout amounts');
requireMatch(refundRuntime, /refund consumed seller earnings reserved for payout/,
  'refund runtime test must reject consuming payout-reserved seller earnings');
requireMatch(refundDraft, /v_seller_reserved > 0[\\s\\S]*?v_seller_available-v_seller_reserved < v_reverse_delta/,
  'refund reversal must preserve pending payout reservations');
if (/if\\s+v_seller_available\\s*<\\s*v_reverse_delta/i.test(refundDraft)) {
  failures.push('refund reversal must allow negative Seller Payable after an already-paid payout');
}
requireMatch(refundRuntime, /refund after paid payout should create -200 paisa Seller Payable debt/,
  'post-payout refund must assert negative Seller Payable debt');
requireMatch(refundRuntime, /future 500-paisa NET should offset -200 debt and leave 300/,
  'future seller NET must offset negative Seller Payable before further payouts');
requireMatch(refundDraft, /v_seller_payable,v_reverse_delta,0[\s\S]*?v_comm_expense,0,v_reverse_delta/,
  'refund commission reversal must debit seller payable and credit commission expense');
requireMatch(refundRuntime, /seller payable to fall from 1,000 to 600 paisa/,
  'partial refund test must assert seller payable reduction');
requireMatch(paymentDraft, /seller-earning:/,
  'payment approval must post one idempotent seller earning journal');
requireMatch(paymentDraft, /account_type='liability'[\s\S]*?for update/i,
  'payment approval must validate and lock the seller payable account');
requireMatch(paymentRuntime, /seller payable should increase to 1,500 paisa/,
  'payment earning runtime balance assertion missing');
requireMatch(paymentRuntime, /approved payment accepted a duplicate review/,
  'payment retry must not duplicate seller earning recognition');
requireMatch(paymentRuntime, /seller earning above order total was accepted/,
  'seller earning must be capped at order total');
requireMatch(paymentRuntime, /payment amount mismatch was approved/,
  'payment amount mismatch fail-closed test missing');

if (failures.length) {
  console.error('Staging payout balance contract failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Staging payment earning, payout balance, and concurrency source contract passed. This is not a PostgreSQL runtime test.');
