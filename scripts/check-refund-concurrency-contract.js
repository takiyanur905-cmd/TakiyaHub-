const fs = require('node:fs');
const rpc = fs.readFileSync('supabase/drafts/20261221_refund_processing_completion_rpcs.sql', 'utf8');
const schema = fs.readFileSync('supabase/drafts/20261221_refund_schema.sql', 'utf8');
const fixture = fs.readFileSync('supabase/tests/refund_completion_concurrency_fixture.sql', 'utf8');
const race = fs.readFileSync('scripts/test-refund-completion-concurrency.sh', 'utf8');
const cancelRace = fs.readFileSync('scripts/test-refund-cancel-processing-race.sh', 'utf8');
const providerRace = fs.readFileSync('scripts/test-refund-provider-reference-race.sh', 'utf8');
const payoutRace = fs.readFileSync('scripts/test-refund-payout-lock-race.sh', 'utf8');
const providerPayoutFixture = fs.readFileSync('supabase/tests/refund_provider_payout_concurrency_fixture.sql', 'utf8');
const workflow = fs.readFileSync('.github/workflows/quality.yml', 'utf8');

const completion = rpc.slice(rpc.indexOf('create or replace function public.admin_complete_refund_request'));
const checks = [
  ['order row lock precedes refund row lock', /for update of o[\s\S]*from public\.refund_requests[\s\S]*for update;/, completion],
  ['payment row is locked before cumulative refund sum', /from public\.payment_records[\s\S]*for update;[\s\S]*select coalesce\(sum\(rr\.amount_minor\)/, completion],
  ['cumulative cap counts completed requests only', /rr\.status = 'completed'[\s\S]*v_total_refunded \+ v_current_total > v_payment\.amount_minor/, completion],
  ['seller accounts lock in deterministic order', /order by a\.seller_id[\s\S]*for update/, completion],
  ['provider reference has normalized unique index', /create unique index refund_requests_provider_reference_uq[\s\S]*lower\(trim\(provider_refund_reference\)\)/, schema],
  ['original over-cap race fixture uses two competing requests', /78000000-0000-0000-0000-000000000001[\s\S]*6000[\s\S]*78000000-0000-0000-0000-000000000002[\s\S]*6000/, fixture],
  ['completion race asserts one winner and one journal', /Expected exactly one concurrent refund completion to succeed[\s\S]*journals[\s\S]*6000/, race],
  ['completion race uses executable shell array expansion', /\"\$\{DB\[@\]\}\"[\s\S]*completed/, race],
  ['completion race contains no escaped shell variable expansions', /^(?![\s\S]*\\\$)[\s\S]*$/, race],
  ['cancellation race uses admin identity and admin cancellation RPC', /request\.jwt\.claim\.sub','22000000-[\s\S]*admin_cancel_refund_request/, cancelRace],
  ['cancellation race competes against processing transition', /admin_cancel_refund_request[\s\S]*admin_mark_refund_processing/, cancelRace],
  ['provider race uses same reference on two distinct refund IDs', /78000000-0000-0000-0000-000000000004[\s\S]*DUPLICATE-REFUND-REF-001[\s\S]*78000000-0000-0000-0000-000000000005[\s\S]*DUPLICATE-REFUND-REF-001/, providerRace],
  ['provider race asserts one completion and one journal', /completed[\s\S]*journals[\s\S]*refs/, providerRace],
  ['provider/payout fixture creates separate-order payments and refund requests', /RACE-PAYMENT-002[\s\S]*RACE-PAYMENT-003[\s\S]*RACE-PAYMENT-004[\s\S]*78000000-0000-0000-0000-000000000006/, providerPayoutFixture],
  ['payout race runs refund completion against distinct-admin payout settlement', /admin_complete_refund_request[\s\S]*admin_review_seller_payout[\s\S]*mark_paid/, payoutRace],
  ['payout race accepts only safe serialized outcomes', /payout_status.*paid[\s\S]*seller_balance.*-500[\s\S]*payout_status.*approved[\s\S]*seller_balance.*6500/, payoutRace],
  ['payout fixture reserves exact pre-refund seller payable', /request_seller_payout\(7000/, providerPayoutFixture],
  ['payout race targets the uniquely marked fixture request', /seller_note='Refund\/payout lock race; exact pre-refund Seller Payable balance'/, payoutRace],
  ['refund settlement requires a different administrator than approver', /v_refund\.reviewed_by = v_actor[\s\S]*A different administrator must complete refund settlement/, completion],
  ['completed refund constraint enforces distinct approver and settler', /reviewed_by <> completed_by/, schema],
  ['concurrent completion fixture uses separate approvers', /concurrent-refund-key-01','22000000-[\s\S]*concurrent-refund-key-02','22000000-0000-0000-0000-000000000002/, providerPayoutFixture],
  ['CI wires all race fixtures and scripts', /refund_provider_payout_concurrency_fixture\.sql[\s\S]*test-refund-provider-reference-race\.sh[\s\S]*test-refund-payout-lock-race\.sh/, workflow],
  ['CI validates both new shell scripts', /bash -n scripts\/test-refund-provider-reference-race\.sh[\s\S]*bash -n scripts\/test-refund-payout-lock-race\.sh/, workflow],
];
const failures = checks.filter(([_, pattern, source]) => !pattern.test(source));
if (failures.length) {
  for (const [name] of failures) process.stderr.write('FAIL: ' + name + '\n');
  process.exit(1);
}
process.stdout.write('Refund concurrency source contract passed (PostgreSQL race execution is separate).\n');
