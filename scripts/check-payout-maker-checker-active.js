const fs = require('node:fs');

const activeDir = 'supabase/migrations';
const activeFiles = fs.readdirSync(activeDir).filter(name => name.endsWith('.sql')).sort();
const activeSql = activeFiles.map(name => fs.readFileSync(activeDir + '/' + name, 'utf8')).join('\n');
const releaseGate = fs.readFileSync('supabase/tests/release_gate_assertions.sql', 'utf8');

const requiredColumns = [
  'approved_by', 'approved_at', 'rejected_by', 'rejected_at',
  'rejection_reason', 'paid_by', 'paid_at'
];
const missingActiveColumns = requiredColumns.filter(column =>
  !new RegExp('\\b' + column + '\\b', 'i').test(activeSql)
);
const requiredConstraints = [
  'seller_payout_approval_actor_time_pair',
  'seller_payout_rejection_actor_time_reason',
  'seller_payout_status_actor_consistency',
  'seller_payout_approver_payer_must_differ'
];
const missingConstraints = requiredConstraints.filter(name => !activeSql.includes(name));
const releaseGateRequiresMakerChecker = requiredConstraints.slice(0, 3)
  .every(name => releaseGate.includes(name));

const matches = [...activeSql.matchAll(
  /create\\s+or\\s+replace\\s+function\\s+public\\.admin_review_seller_payout\\s*\\([\\s\\S]*?\\)\\s*returns[\\s\\S]*?\\$function\\$([\\s\\S]*?)\\$function\\$/gi
)];
const functionBody = matches.length ? matches.at(-1)[1] : '';
const approvalActor = /approved_by\\s*=\\s*v_actor/i.test(functionBody);
const rejectionReason = /length\\(trim\\(p_admin_note\\)\\)\\s*<\\s*5/i.test(functionBody);
const settlementDisabled =
  /if\\s+p_action\\s*=\\s*'mark_paid'\\s+then\\s+raise\\s+exception\\s+'Payout settlement is disabled pending the independent Release Gate'/i.test(functionBody);
const settlementEnabledGuards = [
  /approved_by\\s*(?:<>|!=)\\s*(?:auth\\.uid\\(\\)|v_actor)/i.test(functionBody),
  /paid_by\\s*=\\s*(?:auth\\.uid\\(\\)|v_actor)/i.test(functionBody)
];

const errors = [];
if (!releaseGateRequiresMakerChecker) errors.push('The database Release Gate no longer asserts the core maker-checker constraints.');
if (missingActiveColumns.length) errors.push('Missing active payout columns: ' + missingActiveColumns.join(', '));
if (missingConstraints.length) errors.push('Missing active payout constraints: ' + missingConstraints.join(', '));
if (!functionBody) errors.push('Could not isolate the latest active admin_review_seller_payout function.');
if (!approvalActor) errors.push('Approval must record the authenticated reviewer as approved_by.');
if (!rejectionReason) errors.push('Rejection must require a reason of at least five characters.');
if (functionBody && !settlementDisabled && !settlementEnabledGuards.every(Boolean)) {
  errors.push('Settlement is not explicitly disabled and lacks distinct-actor / paid_by attribution guards.');
}
if (functionBody && settlementDisabled && /update\\s+public\\.seller_payout_requests[\\s\\S]{0,500}status\\s*=\\s*'paid'/i.test(functionBody)) {
  errors.push('Disabled settlement function unexpectedly contains a paid-state update.');
}

if (errors.length) {
  console.error('PAYOUT RELEASE GATE: BLOCKED');
  for (const error of errors) console.error('- ' + error);
  process.exit(1);
}

if (settlementDisabled) {
  console.log('Payout maker-checker schema and review controls are active; settlement is intentionally fail-closed pending the independent Release Gate.');
} else {
  console.log('Payout maker-checker schema and enabled two-person settlement source contract are present.');
}
