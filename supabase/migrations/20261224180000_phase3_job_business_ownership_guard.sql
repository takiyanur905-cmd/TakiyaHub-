-- Prevent an employer from attaching a draft job to another seller's business listing.
-- Preserve admin moderation and allow only an owned, currently published business association.
begin;

drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated
using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
)
with check (
  public.is_admin()
  or (
    employer_id=(select auth.uid())
    and status in ('draft','pending_review','rejected')
    and (
      business_listing_id is null
      or exists (
        select 1
        from public.business_directory_listings b
        where b.id=business_listing_id
          and b.owner_id=(select auth.uid())
          and b.status='published'
      )
    )
  )
);

commit;
