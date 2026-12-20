const fs = require('node:fs');

const migrationPath = 'supabase/migrations/20261220000900_seller_payout_requests.sql';
const draftPath = 'supabase/ops/drafts/main_schema_payout_maker_checker_010_draft.sql';
const matrixPath = 'docs/PAYOUT_LEGACY_ATTRIBUTION_EVIDENCE_MATRIX_2026-12-20.md';
const reviewPath = 'docs/PAYOUT_MAKER_CHECKER_DRAFT_REVIEW_2026-12-20.md';

for (const file of [migrationPath, draftPath, matrixPath, reviewPath]) {
  if (!fs.existsSync(file)) {
    console.error('Legacy payout attribution check: required file missing:', file);
    process.exit(1);
  }
}

const migration = fs.readFileSync(migrationPath, 'utf8');
const draft = fs.readFileSync(draftPath, 'utf8');
const matrix = fs.readFileSync(matrixPath, 'utf8');
const review = fs.readFileSync(reviewPath, 'utf8');
const failures = [];

function block(source, start, end) {
  const a = source.indexOf(start);
  const b = source.indexOf(end, a + start.length);
  return a < 0 || b < 0 ? '' : source.slice(a, b);
}

const approval = block(migration, "if p_action='approve' then", "elsif p_action='reject' then");
const rejection = block(migration, "elsif p_action='reject' then", "end if;\n\n  if v_request.status<>'approved'");
const settlement = block(migration, "if v_request.status<>'approved' then", "end $$;");

if (!approval.includes('reviewed_by=auth.uid()') || !approval.includes('reviewed_at=now()')) {
  failures.push('active migration 009 approval branch no longer records reviewer and review time as expected');
}
if (!rejection.includes('reviewed_by=auth.uid()') || !rejection.includes('reviewed_at=now()')) {
  failures.push('active migration 009 rejection branch no longer records reviewer and review time as expected');
}
if (!settlement.includes('reviewed_by=auth.uid()') || !settlement.includes('paid_at=now()')) {
  failures.push('active migration 009 settlement branch no longer exposes the reviewer-overwrite evidence');
}
if (!settlement.includes('reviewed_at=coalesce(reviewed_at,now())')) {
  failures.push('active migration 009 settlement review-time behaviour changed; re-audit the legacy mapping');
}

for (const phrase of [
  'The original approver is not recoverable from the old row after overwrite',
  'A separate trustworthy approval record is required',
  'not an unpaid request that can safely be cancelled or recreated',
  'owner-approved',
  'No database was queried or changed'
]) {
  if (!matrix.includes(phrase)) failures.push('legacy attribution evidence matrix missing safeguard: ' + phrase);
}

for (const phrase of [
  'Revision 5 — legacy attribution evidence matrix',
  'migration 009 writes `reviewed_by=auth.uid()` again during settlement',
  'no backfill was written'
]) {
  if (!review.includes(phrase)) failures.push('maker-checker review missing legacy evidence conclusion: ' + phrase);
}

if (/set\s+approved_by\s*=\s*reviewed_by/i.test(draft) || /set\s+paid_by\s*=\s*reviewed_by/i.test(draft)) {
  failures.push('draft contains an unsafe blanket actor backfill from the legacy reviewer field');
}
if (!draft.includes('DRAFT ONLY') || !draft.includes('never invent historical approver/payer IDs')) {
  failures.push('maker-checker draft no longer states its fail-closed legacy boundary');
}

if (failures.length) {
  console.error('Legacy payout attribution check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}

console.log('Legacy payout attribution checks passed: active RPC overwrite semantics are documented; no blind historical actor backfill is present.');
