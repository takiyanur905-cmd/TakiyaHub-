-- Public service reviews expose only display-safe fields.
-- Reviewer UUIDs, moderation identities and internal notes remain authenticated-only.
begin;

revoke select on table public.service_reviews from anon;
grant select (product_id, rating, review_text, status, created_at)
  on table public.service_reviews to anon;

commit;
