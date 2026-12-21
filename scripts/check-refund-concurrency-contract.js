const fs = require('node:fs');
const rpc = fs.readFileSync('supabase/drafts/20261221_refund_processing_completion_rpcs.sql', 'utf8');
const schema = fs.readFileSync('supabase/drafts/20261221_refund_schema.sql', 'utf8');
const fixture = fs.readFileSync('supabase/tests/refund_completion_concurrency_fixture.sql', 'utf8');
const race = fs.readFileSync('scripts/test-refund-completion-concurrency.sh', 'utf8');
const cancelRace = fs.readFileSync('scripts/test-refund-cancel-processing-race.sh', 'utf8');
const workflow = fs.readFileSync('.github/workflows/quality.yml', 'utf8');

const completion = rpc.slice(rpc.indexOf('create or replace function public.admin_complete_refund_request'));
const checks = [
  ['order row lock precedes refund row lock', /for update of o[\s\S]*from public\.refund_requests[\s\S]*for update;/, completion],
  ['payment row is locked before cumulative refund sum', /from public\.payment_records[\s\S]*for update;[\s\S]*select coalesce\(sum\(rr\.amount_minor\)/, completion],
  ['cumulative cap counts completed requests only', /rr\.status = 'completed'[\s\S]*v_total_refunded \+ v_current_total > v_payment\.amount_minor/, completion],
  ['seller accounts lock in deterministic order', /order by a\.seller_id[\s\S]*for update/, completion],
  ['provider reference has database unique index', /create unique index refund_requests_provider_reference_uq[\s\S]*lower\(trim\(provider_refund_reference\)\)/, schema],
  ['fixture creates two over-cap competing refunds', /78000000-0000-0000-0000-000000000001[\s\S]*6000[\s\S]*78000000-0000-0000-0000-000000000002[\s\S]*6000/, fixture],
  ['race test asserts exactly one completion', /Expected exactly one concurrent refund completion to succeed/, race],
  ['race test checks one journal and capped amount', /journals[\s\S]*6000[\s\S]*payment_status/, race],
  ['CI installs fixture before race', /Prepare concurrent refund completion fixture[\s\S]*refund_completion_concurrency_fixture\.sql[\s\S]*Run concurrent refund completion and cumulative cap race[\s\S]*bash scripts\/test-refund-completion-concurrency\.sh/, workflow],
  ['CI validates shell syntax', /bash -n scripts\/test-refund-completion-concurrency\.sh/, workflow],
  ['cancellation race uses customer identity for customer cancellation', /request\.jwt\.claim\.sub','21000000-[\\s\\S]*customer_cancel_refund_request/, cancelRace],
  ['cancellation race competes against approved-to-processing transition', /customer_cancel_refund_request[\\s\\S]*admin_mark_refund_processing/, cancelRace],
  ['cancellation race requires exactly one winner and one audit event', /Expected exactly one legal transition[\\s\\S]*transition_events[\\s\\S]*!= \\"1\\"/, cancelRace],
  ['CI runs cancellation race after shared fixture', /Prepare concurrent refund completion fixture[\\s\\S]*refund_completion_concurrency_fixture[\\s\\S]*Run refund cancellation versus processing race[\\s\\S]*test-refund-cancel-processing-race\\.sh/, workflow],
];
const failures = checks.filter(([_, pattern, source]) => !pattern.test(source));
if (failures.length) {
  for (const [name] of failures) process.stderr.write('FAIL: ' + name + '\n');
  process.exit(1);
}
process.stdout.write('Refund concurrency source contract passed (PostgreSQL race execution is separate).\n');
