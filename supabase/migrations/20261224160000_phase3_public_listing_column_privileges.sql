-- Public marketplace listings expose display-safe fields only.
-- Owner identities and moderation notes remain authenticated/admin-only.
begin;

revoke select on table public.classified_listings from anon;
grant select (id,title,description,category,district,price_minor,price_negotiable,contact_method,status,published_at,created_at,updated_at)
  on table public.classified_listings to anon;

revoke select on table public.business_directory_listings from anon;
grant select (id,business_name,category,description,district,address,public_phone,public_email,website_url,status,verified_at,published_at,created_at,updated_at)
  on table public.business_directory_listings to anon;

revoke select on table public.job_posts from anon;
grant select (id,title,description,employment_type,workplace,district,salary_min_minor,salary_max_minor,application_deadline,status,published_at,created_at,updated_at)
  on table public.job_posts to anon;

commit;
