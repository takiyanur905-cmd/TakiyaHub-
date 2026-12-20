-- Runtime tests for the Staging-specific payout migration draft.
\set ON_ERROR_STOP on

-- Apply migration with no pre-existing reviewed rows.
\i supabase/ops/drafts/staging_payout_maker_checker_2026-12-21.sql

-- Finance Admin A approves.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.admin_review_payout(
 '00000000-0000-0000-0000-000000000000','approved','Approval evidence recorded',null
);
