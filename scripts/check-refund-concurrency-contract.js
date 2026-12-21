const fs = require('node:fs');
const rpc = fs.readFileSync('supabase/drafts/20261221_refund_processing_completion_rpcs.sql', 'utf8');
const schema = fs.readFileSync('supabase/drafts/20261221_refund_schema.sql', 'utf8');
const fixture = fs.readFileSync('supabase/tests/refund_completion_concurrency_fixture.sql', 'utf8');
const race = fs.readFileSync('scripts/test-refund-completion-concurrency.sh', 'utf8');
const workflow = fs.readFileSync('.github/workflows/quality.yml', 'utf8');

const completion = rpc.slice(rpc.indexOf('create or replace function public.admin_complete_refund_request'));
const checks = [
  ['order row lock precedes refund row lock', /for update of o[\s\S]*from public\.refund_requests[\s\S]*for update;/],
  ['payment row is locked before cumulative refund sum', /from public\.payment_records[\s\S]*for update;[\s\S]*select coalesce\(sum\(rr\.amount_minor\)/],
  ['cumulative cap counts completed requests only', /rr\.status = 'completed'[\s\S]*v_total_refunded \+ v_current_total > v_payment\.amount_minor/],
  ['seller accounts lock in deterministic order', /order by a\.seller_id[\s\S]*for update/],
  ['provider reference has database unique index', /create unique index refund_requests_provider_reference_uq[\s\S]*lower\(trim\(provider_refund_reference\)\)/],
  ['fixture creates two over-cap competing refunds', /'78000000-0000-0000-0000-000000000001'[\s\S]*6000[\s\S]*'78000000-0000-0000-0000-000000000002'[\s\S]*6000/],
  ['race test asserts exactly one completion', /Expected exactly one concurrent refund completion to succeed/],
  ['race test checks one journal and capped amount', /journals.*6000|refunded.*6000/],
  ['CI installs fixture before race', /Prepare concurrent refund completion fixture[\\s\\S]*refund_completion_concurrency_fixture\\.sql[\\s\\S]*Run concurrent refund completion and cumulative cap race[\\s\\S]*bash scripts\\/test-refund-completion-concurrency\\.sh/],
  ['CI validates shell syntax', /bash -n scripts\/test-refund-completion-concurrency\.sh/],
];
const failures = checks.filter(([_, re]) => !re.test(
  _ === 'order row lock precedes refund row lock' || _ === 'payment row is locked before cumulative refund sum' ||
  _ === 'cumulative cap counts completed requests only' || _ === 'seller accounts lock in deterministic order'
    ? completion : _ === 'provider reference has database unique index' ? schema
    : _ === 'fixture creates two over-cap competing refunds' ? fixture
    : _ === 'race test asserts exactly one completion' || _ === 'race test checks one journal and capped amount' ? race
    : workflow
));
if (failures.length) {
  for (const [name] of failures) process.stderr.write('FAIL: ' + name + '\n');
  process.exit(1);
}
process.stdout.write('Refund concurrency source contract passed (PostgreSQL race execution is separate).\n');
