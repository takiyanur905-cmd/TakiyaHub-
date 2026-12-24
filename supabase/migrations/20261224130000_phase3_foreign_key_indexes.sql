-- Cover the three remaining Phase 3 foreign keys with child-side indexes.
-- These indexes support parent-row deletes/updates and owner/admin joins.
create index if not exists job_posts_business_listing_id_idx
  on public.job_posts(business_listing_id);
create index if not exists marketplace_reports_reviewed_by_idx
  on public.marketplace_reports(reviewed_by);
create index if not exists service_reviews_reviewed_by_idx
  on public.service_reviews(reviewed_by);
