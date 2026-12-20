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

-- Rows that would require evidence-backed disposition before lifecycle constraints validate.
select
  id,
  status,
  reviewed_by,
  reviewed_at,
  paid_at,
  case
    when status='approved' and (reviewed_by is null or reviewed_at is null)
      then 'approved_without_reviewer_evidence'
    when status='paid' and (reviewed_by is null or reviewed_at is null or paid_at is null
      or transfer_reference is null or length(trim(transfer_reference)) < 4)
      then 'paid_without_complete_legacy_evidence'
    when status='rejected' and (reviewed_by is null or reviewed_at is null
      or length(trim(coalesce(admin_note,''))) < 5)
      then 'rejected_without_complete_legacy_evidence'
    when status in ('requested','cancelled') and (reviewed_by is not null or reviewed_at is not null
      or paid_at is not null or transfer_reference is not null)
      then 'unexpected_legacy_review_or_settlement_fields'
  end as disposition_reason
from public.seller_payout_requests
where
  (status='approved' and (reviewed_by is null or reviewed_at is null))
  or (status='paid' and (reviewed_by is null or reviewed_at is null or paid_at is null
      or transfer_reference is null or length(trim(transfer_reference)) < 4))
  or (status='rejected' and (reviewed_by is null or reviewed_at is null
      or length(trim(coalesce(admin_note,''))) < 5))
  or (status in ('requested','cancelled') and (reviewed_by is not null or reviewed_at is not null
      or paid_at is not null or transfer_reference is not null))
order by created_at, id;

-- Expected result before draft validation: zero rows in the second query.
-- Any returned row needs an owner-approved, evidence-backed disposition.
-- Never manufacture approved_by, paid_by, rejected_by, or historical timestamps.
