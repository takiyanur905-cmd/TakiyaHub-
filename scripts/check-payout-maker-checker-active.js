const fs = require('node:fs');

const activeDir = 'supabase/migrations';
const activeFiles = fs.readdirSync(activeDir)
  .filter(name => name.endsWith('.sql'))
  .sort();
const activeSql = activeFiles
  .map(name => fs.readFileSync(`${activeDir}/${name}`, 'utf8'))
  .join('\n');
const releaseGate = fs.readFileSync('supabase/tests/release_gate_assertions.sql', 'utf8');
const draftPath = 'supabase/ops/drafts/main_schema_payout_maker_checker_010_draft.sql';
const draft = fs.existsSync(draftPath) ? fs.readFileSync(draftPath, 'utf8') : '';

const requiredColumns = [
  'approved_by',
  'approved_at',
  'rejected_by',
  'rejected_at',
  'rejection_reason',
  'paid_by',
  'paid_at'
];
const missingActiveColumns = requiredColumns.filter(column =>
  !new RegExp(`\\b${column}\\b`, 'i').test(activeSql)
);
const releaseGateRequiresMakerChecker =
  releaseGate.includes('seller_payout_approval_actor_time_pair') &&
  releaseGate.includes('seller_payout_rejection_actor_time_reason') &&
  releaseGate.includes('seller_payout_status_actor_consistency');

const draftIsClearlySeparated = draft.includes('DRAFT ONLY') ||
  draft.includes('NOT READY TO APPLY') ||
  draft.includes('Do not apply');

if (releaseGateRequiresMakerChecker && missingActiveColumns.length) {
  console.error('PAYOUT RELEASE GATE: BLOCKED');
  console.error('The database Release Gate requires two-person payout attribution, but active migrations do not implement all required columns.');
  console.error('Missing from active migration source:', missingActiveColumns.join(', '));
  console.error('A draft-only migration is present:', Boolean(draft));
  console.error('Draft-only SQL is not counted as an active migration and must not be applied without legacy-row preflight and independent review.');
  process.exit(1);
}

if (releaseGateRequiresMakerChecker && !/paid_by\\s*=\\s*auth\\.uid\\(\\)/i.test(activeSql)) {
  console.error('PAYOUT RELEASE GATE: BLOCKED');
  console.error('Active payout settlement does not record a distinct paid_by actor.');
  process.exit(1);
}

console.log('Active payout migration source satisfies the maker-checker source contract.');
