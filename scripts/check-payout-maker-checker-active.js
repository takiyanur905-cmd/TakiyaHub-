const fs = require('node:fs');

const activeDir = 'supabase/migrations';
const activeFiles = fs.readdirSync(activeDir)
  .filter(name => name.endsWith('.sql'))
  .sort();
const activeSql = activeFiles
  .map(name => fs.readFileSync(activeDir + '/' + name, 'utf8'))
  .join('\n');
const releaseGate = fs.readFileSync('supabase/tests/release_gate_assertions.sql', 'utf8');
const draftPath = 'supabase/ops/drafts/main_schema_payout_maker_checker_010_draft.sql';
const draft = fs.existsSync(draftPath) ? fs.readFileSync(draftPath, 'utf8') : '';

const payoutFunctionMatches = [...activeSql.matchAll(
  /create\\s+or\\s+replace\\s+function\\s+public\\.admin_review_seller_payout\\s*\\([\\s\\S]*?\\)\\s*returns[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$/gi
)];
const payoutFunctionMatch = payoutFunctionMatches.at(-1) || null;
const payoutFunction = payoutFunctionMatch ? payoutFunctionMatch[1] : '';
const settlementDisabled =
  /if\\s+p_action\\s*=\\s*'mark_paid'\\s+then\\s+raise\\s+exception\\s+'Payout settlement is disabled pending the independent Release Gate'/i.test(payoutFunction);

const requiredColumns = settlementDisabled
  ? ['approved_by','approved_at','rejected_by','rejected_at','rejection_reason']
  : ['approved_by','approved_at','rejected_by','rejected_at','rejection_reason','paid_by','paid_at'];
const missingActiveColumns = requiredColumns.filter(column =>
  !new RegExp('\\\\b' + column + '\\\\b', 'i').test(activeSql)
);
const releaseGateRequiresMakerChecker =
  releaseGate.includes('seller_payout_approval_actor_time_pair') &&
  releaseGate.includes('seller_payout_rejection_actor_time_reason') &&
  releaseGate.includes('seller_payout_status_actor_consistency');

const requiredFunctionGuards = [
  ['approval actor attribution', /approved_by\\s*=\\s*(?:auth\\.uid\\(\\)|v_actor)/i],
  ['mandatory rejection reason', /length\\(trim\\(p_admin_note\\)\\)\\s*<\\s*5/i]
];
if (!settlementDisabled) {
  requiredFunctionGuards.push(
    ['distinct approver and payer', /approved_by\\s*(?:<>|!=)\\s*(?:auth\\.uid\\(\\)|v_actor)/i],
    ['settlement actor attribution', /paid_by\\s*=\\s*(?:auth\\.uid\\(\\)|v_actor)/i]
  );
}
const missingFunctionGuards = requiredFunctionGuards
  .filter(([label, pattern]) => !pattern.test(payoutFunction))
  .map(([label]) => label);

const draftIsClearlySeparated =
  /DRAFT ONLY|NOT READY TO APPLY|Do not run until/i.test(draft);

if (releaseGateRequiresMakerChecker && (!payoutFunctionMatch || missingActiveColumns.length || missingFunctionGuards.length)) {
  console.error('PAYOUT RELEASE GATE: BLOCKED');
  if (missingActiveColumns.length) {
    console.error('Missing from active migration source columns:', missingActiveColumns.join(', '));
  }
  if (!payoutFunctionMatch) {
    console.error('The active payout RPC definition could not be isolated.');
  }
  if (missingFunctionGuards.length) {
    console.error('Missing active payout RPC guards:', missingFunctionGuards.join(', '));
  }
  console.error('A draft-only migration is present:', Boolean(draft));
  console.error('Draft is clearly separated from active migrations:', draftIsClearlySeparated);
  console.error('Draft-only SQL is not counted as an active migration and must not be applied without legacy-row preflight and independent review.');
  process.exit(1);
}

console.log('Active payout migration source satisfies the maker-checker source contract.');
