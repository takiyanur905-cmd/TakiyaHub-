const fs = require('node:fs');

const draftPath = 'supabase/ops/drafts/main_schema_payout_maker_checker_010_draft.sql';
const reviewPath = 'docs/PAYMENT_ORDER_PAYOUT_SECURITY_MATRIX_2026-12-20.md';
for (const file of [draftPath, reviewPath]) {
  if (!fs.existsSync(file)) {
    console.error('Payout maker-checker check: required file missing:', file);
    process.exit(1);
  }
}

const sql = fs.readFileSync(draftPath, 'utf8');
const review = fs.readFileSync(reviewPath, 'utf8');
const releaseAssertions = fs.readFileSync('supabase/tests/release_gate_assertions.sql', 'utf8');
const failures = [];
const dollarMarkers = (sql.match(/\$\$/g) || []).length;
if (dollarMarkers === 0 || dollarMarkers % 2 !== 0) failures.push('SQL dollar-quote delimiters are missing or unbalanced');
if (/\nend \$;\n/.test(sql)) failures.push('single-dollar PL/pgSQL function terminator found');
if (/^do \$(?=\r?$)/m.test(sql)) failures.push('DO block opener uses a single dollar instead of the $ delimiter');
const doOpeners = (sql.match(/^do \$\$(?=\r?$)/gm) || []).length;
if (doOpeners !== 2) failures.push('Expected exactly two anonymous DO $$ blocks in the reviewed draft');

function requireText(text, phrase, message) {
  if (!text.includes(phrase)) failures.push(message);
}

requireText(sql, 'add column if not exists approved_by', 'approval actor column missing');
requireText(sql, 'add column if not exists approved_at', 'approval timestamp column missing');
requireText(sql, 'add column if not exists rejected_at', 'rejection timestamp column missing');
requireText(sql, 'add column if not exists rejection_reason', 'mandatory rejection reason field missing');
requireText(sql, 'add column if not exists paid_by', 'settlement actor column missing');
requireText(sql, 'approved_by <> paid_by', 'database actor inequality constraint missing');
requireText(sql, "paid_by is not null and paid_at is not null and approved_by <> paid_by", 'paid lifecycle must require a distinct payer and settlement timestamp');
requireText(sql, 'seller_payout_approval_actor_time_pair', 'approval actor/time consistency constraint missing');
requireText(sql, 'seller_payout_rejection_actor_time_reason', 'rejection actor/time/reason consistency constraint missing');
requireText(sql, 'seller_payout_status_actor_consistency', 'payout lifecycle status consistency constraint missing');
requireText(sql, "status='requested' and reviewed_by is null and reviewed_at is null and approved_by is null and approved_at is null", 'new requested payouts must not carry legacy review or approval metadata');
requireText(sql, "status='cancelled' and reviewed_by is null and reviewed_at is null and approved_by is null and approved_at is null", 'cancelled payouts must not carry legacy review or approval metadata');
requireText(sql, 'reviewed_by=approved_by and reviewed_at=approved_at', 'paid lifecycle must preserve original approval attribution');
requireText(sql, 'reviewed_by=rejected_by and reviewed_at=rejected_at', 'rejected lifecycle review attribution must be consistent');
requireText(sql, 'validate constraint seller_payout_status_actor_consistency', 'legacy lifecycle rows are not fail-closed validated');
requireText(sql, 'for update;', 'payout row lock missing');
requireText(sql, 'v_request.approved_by=auth.uid()', 'same-admin settlement rejection missing');
requireText(sql, 'different finance administrator must confirm settlement', 'maker-checker rejection message missing');
requireText(sql, 'create table if not exists public.seller_payout_events', 'append-only payout event table missing');
requireText(sql, 'create trigger seller_payout_event_capture', 'status event capture trigger missing');
requireText(sql, 'after insert or update on public.seller_payout_requests', 'initial request creation event capture missing');
requireText(sql, "if tg_op = 'INSERT' then", 'INSERT-safe event trigger branch missing');
requireText(sql, 'v_status_changed := new.status is distinct from old.status;', 'event trigger must avoid reading OLD on INSERT');
requireText(sql, 'if v_status_changed then', 'event trigger status-change guard missing');
requireText(sql, 'A rejection reason of at least 5 characters is required', 'mandatory rejection reason enforcement missing');
const approveStart = sql.indexOf("set status='approved'");
const rejectStart = sql.indexOf("set status='rejected'");
const paidStart = sql.indexOf("set status='paid'");
const updateEnd = (start) => start < 0 ? -1 : sql.indexOf('where id=p_request_id;', start);
const approveUpdate = approveStart < 0 || updateEnd(approveStart) < 0 ? '' : sql.slice(approveStart, updateEnd(approveStart));
const rejectUpdate = rejectStart < 0 || updateEnd(rejectStart) < 0 ? '' : sql.slice(rejectStart, updateEnd(rejectStart));
const paidUpdate = paidStart < 0 || updateEnd(paidStart) < 0 ? '' : sql.slice(paidStart, updateEnd(paidStart));
if (!approveUpdate.includes('reviewed_by=v_actor') || !approveUpdate.includes('approved_by=v_actor') || !approveUpdate.includes('approved_at=now()')) {
  failures.push('approval must record reviewer, approver and approval timestamp together');
}
if (!rejectUpdate.includes('reviewed_by=v_actor') || !rejectUpdate.includes('rejected_by=v_actor') || !rejectUpdate.includes('rejected_at=now()') || !rejectUpdate.includes('rejection_reason=trim(p_admin_note)')) {
  failures.push('rejection must record reviewer, rejector, timestamp and reason together');
}
if (!paidUpdate.includes('paid_by=v_actor') || !paidUpdate.includes('paid_at=now()')) {
  failures.push('settlement must record payer and paid timestamp');
}
if (/reviewed_by\s*=|reviewed_at\s*=/.test(paidUpdate)) {
  failures.push('settlement must preserve the original approval reviewer and timestamp');
}

requireText(sql, 'create trigger seller_payout_events_immutable', 'audit immutability trigger missing');
requireText(sql, 'before truncate on public.seller_payout_events', 'audit truncate guard missing');
requireText(sql, 'seller_payout_events_owner_admin_read', 'seller/admin event visibility policy missing');
requireText(sql, 'revoke all on public.seller_payout_events from public, anon, authenticated', 'audit table direct grants are not revoked');
requireText(sql, 'grant select on public.seller_payout_events to authenticated', 'authenticated read grant for RLS-protected audit events missing');
requireText(sql, 'security definer', 'event capture must use a controlled definer context');
requireText(sql, "revoke all on function public.capture_seller_payout_event() from public, anon, authenticated", 'event capture function direct execution is not revoked');
requireText(sql, 'ledger_transaction_is_balanced', 'balanced ledger check missing');
requireText(sql, 'revoke all on function public.admin_review_seller_payout', 'RPC PUBLIC/anon revoke missing');
requireText(sql, 'grant execute on function public.admin_review_seller_payout', 'authenticated RPC grant missing');
requireText(sql, "if v_actor is null or not public.is_admin() then", 'payout review RPC must reject unauthenticated/non-admin actors');
requireText(sql, "p_action not in ('approve','reject','mark_paid')", 'payout review RPC must reject unknown actions');
requireText(sql, "if v_request.status<>'requested' then", 'approval/rejection must be restricted to requested payout state');
requireText(sql, "if v_request.status<>'approved' then", 'settlement must be restricted to approved payout state');
requireText(sql, "where id=p_request_id\n  for update;", 'payout row must be locked before lifecycle transition');
requireText(sql, "where seller_id=v_request.seller_id\n    and account_type='liability' and is_active and currency='BDT'\n  for update;", 'seller payable account must be locked during settlement');
requireText(sql, "length(trim(p_transfer_reference))<4", 'external transfer reference minimum length check missing');
requireText(sql, "length(trim(p_transfer_reference))>200", 'external transfer reference maximum length check missing');
requireText(sql, "insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)", 'settlement must create a uniquely referenced ledger transaction');
requireText(sql, "insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)", 'settlement must post balanced ledger entries');
requireText(sql, "if not public.ledger_transaction_is_balanced(v_tx) then", 'settlement must verify ledger balance before marking paid');
requireText(sql, "new.id,new.seller_id,v_old_status,new.status::text,auth.uid()", 'audit event must record authenticated actor identity');
requireText(sql, "using (\n    public.is_admin()\n    or exists (", 'audit event read policy must include admin and seller ownership paths');
requireText(sql, "where r.id=payout_request_id and r.seller_id=(select auth.uid())", 'seller audit-event reads must be scoped to own payout request');
requireText(sql, "before update or delete on public.seller_payout_events", 'audit events must reject row update and delete');

requireText(sql, 'DRAFT ONLY', 'draft-only warning missing');
requireText(sql, 'does not send money', 'no-transfer boundary missing');
requireText(review, 'currently not enforced by migration 009', 'release matrix does not disclose current migration gap');
requireText(releaseAssertions, "end $$;\n\nselect 'TakiyaHub database security assertions passed'", 'database Release Gate anonymous block must close with a balanced dollar-quote delimiter');
requireText(releaseAssertions, "pg_get_constraintdef(oid) like '%paid_by IS NOT NULL%'", 'database Release Gate must assert a recorded payer');
requireText(releaseAssertions, "pg_get_constraintdef(oid) like '%paid_at IS NOT NULL%'", 'database Release Gate must assert a settlement timestamp');
requireText(releaseAssertions, "pg_get_constraintdef(oid) like '%approved_by <> paid_by%'", 'database Release Gate must assert distinct approver and payer');
requireText(releaseAssertions, "pg_get_constraintdef(oid) like '%status = ''requested''%reviewed_by IS NULL%reviewed_at IS NULL%'", 'database Release Gate must reject legacy review metadata on requested payouts');
requireText(releaseAssertions, "pg_get_constraintdef(oid) like '%status = ''cancelled''%reviewed_by IS NULL%reviewed_at IS NULL%'", 'database Release Gate must reject legacy review metadata on cancelled payouts');
requireText(releaseAssertions, "has_table_privilege('authenticated','public.seller_payout_events','INSERT')", 'database Release Gate must deny direct audit-event writes');
requireText(releaseAssertions, "not has_table_privilege('authenticated','public.seller_payout_events','SELECT')", 'database Release Gate must require authenticated RLS-protected event reads');
requireText(releaseAssertions, "policyname='seller_payout_events_owner_admin_read'", 'database Release Gate must verify seller/admin event visibility policy');
requireText(releaseAssertions, "p.proname='capture_seller_payout_event'", 'database Release Gate must inspect the protected event capture function');

if (/supabase\/migrations\//.test(draftPath)) {
  failures.push('Draft must not be placed in the active migrations directory');
}

if (failures.length) {
  console.error('Payout maker-checker source check failed:');
  for (const failure of failures) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Payout maker-checker draft checks passed. This is a source-contract check only, not SQL execution or a runtime security test.');
