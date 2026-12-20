-- READ-ONLY legacy payout preflight.
-- Run only against an isolated clone of the main schema after migrations 001-009.
-- This file contains SELECT statements only. It does not alter or disclose payout data externally.
-- Review aggregate counts before considering the maker-checker draft.

select
  status,
  count(*) as request_count,
  count(*) filter (where reviewed_by is null) as missing_reviewer_count,
  count(*) filter (where reviewed_at is null) as missing_review_time_count,
  count(*) filter (where paid_at is null) as missing_paid_time_count,
  count(*) filter (where transfer_reference is null or length(trim(transfer_reference)) < 4) as missing_transfer_reference_count
from public.seller_payout_requests
group by status
order by status;

-- Every legacy approved/paid/rejected row requires evidence-backed disposition: migration 009
-- has only one reviewer field and cannot prove the separate approver/payer identities added here.
select
  id,
  status,
  reviewed_by,
  reviewed_at,
  paid_at,
  case
    when status='approved'
      then 'legacy_approved_requires_new_actor_attribution_review'
    when status='paid'
      then 'legacy_paid_requires_new_approver_and_payer_attribution_review'
    when status='rejected'
      then 'legacy_rejected_requires_new_actor_time_reason_attribution_review'
    when status in ('requested','cancelled') and (reviewed_by is not null or reviewed_at is not null
      or paid_at is not null or transfer_reference is not null)
      then 'unexpected_legacy_review_or_settlement_fields'
  end as disposition_reason
from public.seller_payout_requests
where
  status in ('approved','paid','rejected')
  or (status in ('requested','cancelled') and (reviewed_by is not null or reviewed_at is not null
      or paid_at is not null or transfer_reference is not null))
order by created_at, id;

-- Every row returned by the second query requires an owner-approved, evidence-backed disposition.
-- A zero-row result means no approved/paid/rejected rows and no unexpected review/settlement
-- metadata on requested/cancelled rows. It is NOT expected to be zero when historical rows exist.
-- All legacy approved/paid/rejected rows are deliberately listed even when their old fields look complete.
-- Never manufacture approved_by, paid_by, rejected_by, or historical timestamps.
