const fs = require('node:fs');
const sql = fs.readFileSync(
  'supabase/ops/drafts/staging_refund_completion_delta_maker_checker_2026-12-21.sql',
  'utf8'
);
const required = [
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
const target = sql.indexOf('v_target_reverse :=');
const paymentLock = sql.indexOf('from public.payments');
const priorSum = sql.indexOf('from public.commission_adjustments');
if (!(paymentLock >= 0 && paymentLock < priorSum && priorSum < target)) {
  throw new Error('Refund draft lock/prior-balance/calculation ordering is unsafe');
}
console.log('Staging refund delta + maker-checker draft static contract passed');
