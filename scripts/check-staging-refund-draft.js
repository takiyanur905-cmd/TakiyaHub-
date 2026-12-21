const fs = require('node:fs');
const runtimeTest = fs.readFileSync(
  'supabase/tests/staging_refund_completion_delta_runtime.sql',
  'utf8'
);
const fixture = fs.readFileSync(
  'supabase/tests/staging_payout_maker_checker_fixture.sql',
  'utf8'
);
const sql = fs.readFileSync(
  'supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql',
  'utf8'
);
const required = [

  [/revoke truncate, trigger, references on all tables in schema public from anon, authenticated/i, 'global RLS-bypass privilege removal'],

  [/revoke all on table public\.refunds, public\.refund_reviews,[\s\S]*?public\.affiliate_commission_adjustments[\s\S]*?from anon, authenticated/i, 'remove broad client table privileges'],
  [/grant select on table public\.refunds, public\.refund_reviews,[\s\S]*?public\.affiliate_commission_adjustments[\s\S]*?to authenticated/i, 'preserve authenticated read-only access'],
  [/create or replace function public\.admin_review_refund/i, 'server-side refund approval RPC'],
  [/p_decision is null or p_decision not in \('approved','rejected'\)/i, 'strict refund decision validation'],
  [/refund is not awaiting review/i, 'refund approval state transition'],
  [/requester cannot approve own refund/i, 'requester self-approval prevention'],
  [/v_seller_reserved\\s*>\\s*0[\\s\\S]*?v_seller_available-v_seller_reserved\\s*<\\s*v_reverse_delta/i, 'pending payout reservations remain protected while post-payout debt is allowed'],
  [/revoke all on function public\.admin_review_refund/i, 'refund approval privilege reset'],
  [/grant execute on function public\.admin_review_refund/i, 'authenticated RPC grant with finance-admin gate'],
  [/set search_path to ''/i, 'empty search_path'],
  [/decision\s*=\s*'approved'/i, 'approved refund reviewer lookup'],
  [/v_approver\s*=\s*auth\.uid\(\)/i, 'distinct refund completer'],
  [/from public\.payments[\s\S]*?for update/i, 'payment row serialization'],
  [/sum\(amount_paisa\)[\s\S]*?from public\.commission_adjustments/i, 'prior commission adjustments'],
  [/v_reverse_delta\s*:=\s*greatest\(v_target_reverse\s*-\s*v_prior_adjustments,\s*0\)/i, 'cumulative target delta calculation'],
  [/commission_adjustments[\s\S]*?v_reverse_delta/i, 'adjustment posts only delta'],
  [/journal_lines[\s\S]*?v_reverse_delta/i, 'commission journal posts only delta'],
  [/refund-commission:/i, 'per-refund commission journal idempotency'],
  [/refund journal already exists/i, 'fail-closed existing refund journal'],
  [/revoke all on function public\.admin_complete_refund/i, 'explicit privilege reset']
];
for (const [pattern, label] of required) {
  if (!pattern.test(sql)) throw new Error('Missing refund draft contract: ' + label);
}
for (const [pattern, label] of [
  [/create trigger refunds_adjust_affiliate_commission/i, 'affiliate refund adjustment trigger in fixture'],
  [/affiliate_commission_adjustments[\s\S]*?v_target_adjustment/i, 'affiliate cumulative refund delta trigger']
]) {
  if (!pattern.test(fixture)) throw new Error('Missing affiliate refund fixture contract: ' + label);
}
if (/^do \$(?!\$)/m.test(runtimeTest) || /^end \$(?!\$);/m.test(runtimeTest)) {
  throw new Error('Refund runtime test contains a malformed dollar-quote delimiter');
}
if (!/admin_review_refund\([^;]*'approved'/is.test(runtimeTest)) {
  throw new Error('Runtime test must exercise the server-side refund approval RPC');
}
if (!runtimeTest.includes('refund consumed seller payable reserved by a pending payout')) {
  throw new Error('Runtime test must prove a pending payout reservation cannot be consumed by a refund');
}
if (/insert into public\.refund_reviews/i.test(runtimeTest)) {
  throw new Error('Runtime test must not forge approval evidence with direct table inserts');
}
const target = sql.indexOf('v_target_reverse :=');
const paymentLock = sql.indexOf('from public.payments');
const priorSum = sql.indexOf('from public.commission_adjustments');
if (!(paymentLock >= 0 && paymentLock < priorSum && priorSum < target)) {
  throw new Error('Refund draft lock/prior-balance/calculation ordering is unsafe');
}
console.log('Staging refund delta + maker-checker draft static contract passed');
