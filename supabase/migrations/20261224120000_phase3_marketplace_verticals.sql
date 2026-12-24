-- Phase 3 marketplace verticals: classifieds, business directory, jobs and lead generation.
-- Services continue to use the existing moderated products(delivery_type='service') workflow.
-- This migration is additive and deliberately does not enable payments, commissions or payouts.
begin;

create table if not exists public.classified_listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references public.profiles(id) on delete set null,
  title text not null check (length(trim(title)) between 5 and 160),
  description text not null check (length(trim(description)) between 20 and 5000),
  category text not null check (length(trim(category)) between 2 and 80),
  district text not null check (length(trim(district)) between 2 and 80),
  price_minor bigint check (price_minor is null or price_minor between 0 and 9000000000000000),
  price_negotiable boolean not null default false,
  contact_method text not null default 'platform' check (contact_method in ('platform','phone')),
  status text not null default 'draft' check (status in ('draft','pending_review','published','rejected','archived')),
  moderation_note text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists classified_public_search_idx
  on public.classified_listings(status,district,category,created_at desc);
create index if not exists classified_owner_idx
  on public.classified_listings(owner_id,created_at desc);

create table if not exists public.business_directory_listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete restrict,
  business_name text not null check (length(trim(business_name)) between 2 and 160),
  category text not null check (length(trim(category)) between 2 and 80),
  description text not null check (length(trim(description)) between 20 and 5000),
  district text not null check (length(trim(district)) between 2 and 80),
  address text,
  public_phone text,
  public_email text,
  website_url text,
  status text not null default 'draft' check (status in ('draft','pending_review','published','rejected','archived')),
  verified_at timestamptz,
  moderation_note text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (website_url is null or website_url ~* '^https?://'),
  check (public_email is null or public_email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
);
create index if not exists business_directory_public_search_idx
  on public.business_directory_listings(status,district,category,created_at desc);
create index if not exists business_directory_owner_idx
  on public.business_directory_listings(owner_id,created_at desc);

create table if not exists public.job_posts (
  id uuid primary key default gen_random_uuid(),
  employer_id uuid references public.profiles(id) on delete set null,
  business_listing_id uuid references public.business_directory_listings(id) on delete set null,
  title text not null check (length(trim(title)) between 5 and 160),
  description text not null check (length(trim(description)) between 30 and 8000),
  employment_type text not null check (employment_type in ('full_time','part_time','contract','internship','remote')),
  workplace text not null check (workplace in ('onsite','hybrid','remote')),
  district text,
  salary_min_minor bigint check (salary_min_minor is null or salary_min_minor between 0 and 9000000000000000),
  salary_max_minor bigint check (salary_max_minor is null or salary_max_minor between 0 and 9000000000000000),
  application_deadline date,
  status text not null default 'draft' check (status in ('draft','pending_review','published','rejected','closed','archived')),
  moderation_note text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (salary_min_minor is null or salary_max_minor is null or salary_max_minor>=salary_min_minor)
);
create index if not exists job_posts_public_search_idx
  on public.job_posts(status,workplace,employment_type,district,created_at desc);
create index if not exists job_posts_employer_idx
  on public.job_posts(employer_id,created_at desc);

create table if not exists public.job_applications (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.job_posts(id) on delete restrict,
  applicant_id uuid references public.profiles(id) on delete set null,
  cover_note text not null check (length(trim(cover_note)) between 20 and 4000),
  contact_email text not null check (length(trim(contact_email)) between 5 and 254 and contact_email ~* '^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+
  consent_text text not null check (consent_text='আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।'),
  consented_at timestamptz not null default now(),
  status text not null default 'submitted' check (status in ('submitted','reviewing','shortlisted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(job_id,applicant_id)
);
create index if not exists job_applications_owner_idx on public.job_applications(applicant_id,created_at desc);
create index if not exists job_applications_job_idx on public.job_applications(job_id,created_at desc);

create table if not exists public.business_leads (
  id uuid primary key default gen_random_uuid(),
  business_listing_id uuid not null references public.business_directory_listings(id) on delete restrict,
  submitter_id uuid references public.profiles(id) on delete set null,
  contact_name text not null check (length(trim(contact_name)) between 2 and 120),
  contact_email text not null check (length(trim(contact_email)) between 5 and 254),
  contact_phone text check (contact_phone is null or (length(trim(contact_phone)) between 7 and 30 and contact_phone ~ '^[+0-9() -]+ (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  status='published' or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  status='published' or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or (nullif(trim(coalesce(p_contact_phone,'')),'') is not null and (length(trim(p_contact_phone)) not between 7 and 30 or trim(p_contact_phone) !~ '^[+0-9() -]+ <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    if p_approve and not exists(select 1 from public.classified_listings l join public.profiles owner on owner.id=l.owner_id
      where l.id=p_listing_id and owner.is_active=true) then raise exception 'Only an active account can publish a classified listing'; end if;
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    if p_approve and not exists(select 1 from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
      where b.id=p_listing_id and owner.role='seller' and owner.is_active=true) then raise exception 'Only an active approved seller can publish a business listing'; end if;
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    if p_approve and not exists(select 1 from public.job_posts j join public.profiles employer on employer.id=j.employer_id
      where j.id=p_listing_id and employer.role='seller' and employer.is_active=true) then raise exception 'Only an active approved seller can publish a job'; end if;
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
),
  consent_text text not null check (consent_text='আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।'),
  consented_at timestamptz not null default now(),
  status text not null default 'submitted' check (status in ('submitted','reviewing','shortlisted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(job_id,applicant_id)
);
create index if not exists job_applications_owner_idx on public.job_applications(applicant_id,created_at desc);
create index if not exists job_applications_job_idx on public.job_applications(job_id,created_at desc);

create table if not exists public.business_leads (
  id uuid primary key default gen_random_uuid(),
  business_listing_id uuid not null references public.business_directory_listings(id) on delete restrict,
  submitter_id uuid references public.profiles(id) on delete set null,
  contact_name text not null check (length(trim(contact_name)) between 2 and 120),
  contact_email text not null check (length(trim(contact_email)) between 5 and 254),
  contact_phone text,
  message text not null check (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.role='seller' and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date)
   and exists(select 1 from public.profiles p where p.id=employer_id and p.role='seller' and p.is_active=true))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
)),
  message text not null check (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.role='seller' and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date)
   and exists(select 1 from public.profiles p where p.id=employer_id and p.role='seller' and p.is_active=true))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
),
  consent_text text not null check (consent_text='আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।'),
  consented_at timestamptz not null default now(),
  status text not null default 'submitted' check (status in ('submitted','reviewing','shortlisted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(job_id,applicant_id)
);
create index if not exists job_applications_owner_idx on public.job_applications(applicant_id,created_at desc);
create index if not exists job_applications_job_idx on public.job_applications(job_id,created_at desc);

create table if not exists public.business_leads (
  id uuid primary key default gen_random_uuid(),
  business_listing_id uuid not null references public.business_directory_listings(id) on delete restrict,
  submitter_id uuid references public.profiles(id) on delete set null,
  contact_name text not null check (length(trim(contact_name)) between 2 and 120),
  contact_email text not null check (length(trim(contact_email)) between 5 and 254),
  contact_phone text,
  message text not null check (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.role='seller' and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date)
   and exists(select 1 from public.profiles p where p.id=employer_id and p.role='seller' and p.is_active=true))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
))
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
),
  consent_text text not null check (consent_text='আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।'),
  consented_at timestamptz not null default now(),
  status text not null default 'submitted' check (status in ('submitted','reviewing','shortlisted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(job_id,applicant_id)
);
create index if not exists job_applications_owner_idx on public.job_applications(applicant_id,created_at desc);
create index if not exists job_applications_job_idx on public.job_applications(job_id,created_at desc);

create table if not exists public.business_leads (
  id uuid primary key default gen_random_uuid(),
  business_listing_id uuid not null references public.business_directory_listings(id) on delete restrict,
  submitter_id uuid references public.profiles(id) on delete set null,
  contact_name text not null check (length(trim(contact_name)) between 2 and 120),
  contact_email text not null check (length(trim(contact_email)) between 5 and 254),
  contact_phone text,
  message text not null check (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.role='seller' and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date)
   and exists(select 1 from public.profiles p where p.id=employer_id and p.role='seller' and p.is_active=true))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
)),
  message text not null check (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.role='seller' and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date)
   and exists(select 1 from public.profiles p where p.id=employer_id and p.role='seller' and p.is_active=true))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
),
  consent_text text not null check (consent_text='আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।'),
  consented_at timestamptz not null default now(),
  status text not null default 'submitted' check (status in ('submitted','reviewing','shortlisted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(job_id,applicant_id)
);
create index if not exists job_applications_owner_idx on public.job_applications(applicant_id,created_at desc);
create index if not exists job_applications_job_idx on public.job_applications(job_id,created_at desc);

create table if not exists public.business_leads (
  id uuid primary key default gen_random_uuid(),
  business_listing_id uuid not null references public.business_directory_listings(id) on delete restrict,
  submitter_id uuid references public.profiles(id) on delete set null,
  contact_name text not null check (length(trim(contact_name)) between 2 and 120),
  contact_email text not null check (length(trim(contact_email)) between 5 and 254),
  contact_phone text,
  message text not null check (length(trim(message)) between 10 and 3000),
  consent_text text not null check (length(trim(consent_text)) between 10 and 1000),
  consented_at timestamptz not null,
  status text not null default 'new' check (status in ('new','contacted','qualified','closed','spam','erasure_requested')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists business_leads_listing_idx on public.business_leads(business_listing_id,created_at desc);
create index if not exists business_leads_submitter_idx on public.business_leads(submitter_id,created_at desc);

-- Every new marketplace table has RLS enabled and explicit client grants.
alter table public.classified_listings enable row level security;
alter table public.business_directory_listings enable row level security;
alter table public.job_posts enable row level security;
alter table public.job_applications enable row level security;
alter table public.business_leads enable row level security;

drop policy if exists classified_public_owner_admin_read on public.classified_listings;
create policy classified_public_owner_admin_read on public.classified_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists classified_owner_insert on public.classified_listings;
create policy classified_owner_insert on public.classified_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role in ('customer','seller'))
);
drop policy if exists classified_owner_update on public.classified_listings;
create policy classified_owner_update on public.classified_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists business_directory_public_owner_admin_read on public.business_directory_listings;
create policy business_directory_public_owner_admin_read on public.business_directory_listings
for select to anon,authenticated using (
  (status='published' and exists(select 1 from public.profiles p where p.id=owner_id and p.role='seller' and p.is_active=true))
  or owner_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists business_directory_owner_insert on public.business_directory_listings;
create policy business_directory_owner_insert on public.business_directory_listings
for insert to authenticated with check (
  owner_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
);
drop policy if exists business_directory_owner_update on public.business_directory_listings;
create policy business_directory_owner_update on public.business_directory_listings
for update to authenticated using (
  (owner_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (owner_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_posts_public_owner_admin_read on public.job_posts;
create policy job_posts_public_owner_admin_read on public.job_posts
for select to anon,authenticated using (
  (status='published' and (application_deadline is null or application_deadline>=current_date)
   and exists(select 1 from public.profiles p where p.id=employer_id and p.role='seller' and p.is_active=true))
  or employer_id=(select auth.uid()) or public.is_admin()
);
drop policy if exists job_posts_employer_insert on public.job_posts;
create policy job_posts_employer_insert on public.job_posts
for insert to authenticated with check (
  employer_id=(select auth.uid()) and status in ('draft','pending_review')
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='seller' and p.is_active=true)
  and (business_listing_id is null or exists(
    select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()) and b.status='published'
  ))
);
drop policy if exists job_posts_employer_update on public.job_posts;
create policy job_posts_employer_update on public.job_posts
for update to authenticated using (
  (employer_id=(select auth.uid()) and status in ('draft','rejected')) or public.is_admin()
) with check (
  (employer_id=(select auth.uid()) and status in ('draft','pending_review','rejected')) or public.is_admin()
);

drop policy if exists job_applications_applicant_employer_admin_read on public.job_applications;
create policy job_applications_applicant_employer_admin_read on public.job_applications
for select to authenticated using (
  applicant_id=(select auth.uid()) or public.is_admin()
  or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);
drop policy if exists job_applications_applicant_insert on public.job_applications;
create policy job_applications_applicant_insert on public.job_applications
for insert to authenticated with check (
  applicant_id=(select auth.uid()) and status='submitted'
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_active=true and p.role='customer')
  and exists(select 1 from public.job_posts j where j.id=job_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
    and j.employer_id<>(select auth.uid()))
);
drop policy if exists job_applications_employer_update on public.job_applications;
create policy job_applications_employer_update on public.job_applications
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.job_posts j where j.id=job_id and j.employer_id=(select auth.uid()))
);

-- Lead PII is private: no direct client SELECT or INSERT. Submit through the consent-checking RPC.
drop policy if exists business_leads_owner_admin_read on public.business_leads;
create policy business_leads_owner_admin_read on public.business_leads
for select to authenticated using (
  public.is_admin() or submitter_id=(select auth.uid())
  or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);
drop policy if exists business_leads_business_status_update on public.business_leads;
create policy business_leads_business_status_update on public.business_leads
for update to authenticated using (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
) with check (
  public.is_admin() or exists(select 1 from public.business_directory_listings b
    where b.id=business_listing_id and b.owner_id=(select auth.uid()))
);

create or replace function public.submit_business_lead(
  p_business_listing_id uuid,
  p_contact_name text,
  p_contact_email text,
  p_contact_phone text,
  p_message text,
  p_consent_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then
    raise exception 'Active account required';
  end if;
  if length(trim(coalesce(p_contact_name,''))) not between 2 and 120
     or length(trim(coalesce(p_contact_email,''))) not between 5 and 254
     or p_contact_email !~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(trim(coalesce(p_message,''))) not between 10 and 3000
     or trim(coalesce(p_consent_text,'')) <> 'আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' then
    raise exception 'Valid contact details, message and explicit consent are required';
  end if;
  if not exists(select 1 from public.business_directory_listings b
    join public.profiles owner on owner.id=b.owner_id
    where b.id=p_business_listing_id and b.status='published'
      and owner.role='seller' and owner.is_active=true) then
    raise exception 'Published active business not found';
  end if;
  insert into public.business_leads(
    business_listing_id,submitter_id,contact_name,contact_email,contact_phone,
    message,consent_text,consented_at
  ) values (
    p_business_listing_id,auth.uid(),trim(p_contact_name),lower(trim(p_contact_email)),
    nullif(trim(coalesce(p_contact_phone,'')),''),trim(p_message),trim(p_consent_text),now()
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;

create or replace function public.review_phase3_listing(
  p_listing_type text,p_listing_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_listing_type not in ('classified','business','job') then raise exception 'Unsupported listing type'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  if p_listing_type='classified' then
    update public.classified_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  elsif p_listing_type='business' then
    update public.business_directory_listings set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      verified_at=case when p_approve then now() else null end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  else
    update public.job_posts set
      status=case when p_approve then 'published' else 'rejected' end,
      moderation_note=case when p_approve then null else trim(p_note) end,
      published_at=case when p_approve then now() else null end,updated_at=now()
    where id=p_listing_id and status='pending_review';
  end if;
  if not found then raise exception 'Pending Phase 3 listing not found'; end if;
end $$;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

-- Public catalog grants are read-only; personal lead/job-application data remains authenticated-only.
grant select on public.classified_listings,public.business_directory_listings,public.job_posts to anon,authenticated;
grant insert,update on public.classified_listings,public.business_directory_listings,public.job_posts to authenticated;
grant select,insert on public.job_applications to authenticated;
revoke update on public.job_applications from authenticated;
grant update(status) on public.job_applications to authenticated;
grant select on public.business_leads to authenticated;
revoke update on public.business_leads from authenticated;
grant update(status) on public.business_leads to authenticated;
revoke all on public.business_leads from anon;
revoke all on public.job_applications from anon;
revoke all on function public.submit_business_lead(uuid,text,text,text,text,text) from public,anon,service_role;
revoke all on function public.review_phase3_listing(text,uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_business_lead(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.review_phase3_listing(text,uuid,boolean,text) to authenticated;

create trigger classified_listings_updated_at before update on public.classified_listings
for each row execute function public.set_updated_at();
create trigger business_directory_updated_at before update on public.business_directory_listings
for each row execute function public.set_updated_at();
create trigger job_posts_updated_at before update on public.job_posts
for each row execute function public.set_updated_at();
create trigger job_applications_updated_at before update on public.job_applications
for each row execute function public.set_updated_at();
create trigger business_leads_updated_at before update on public.business_leads
for each row execute function public.set_updated_at();


-- Private abuse-report workflow for public Marketplace listings.
create table if not exists public.marketplace_reports (
 id uuid primary key default gen_random_uuid(),
 target_type text not null check(target_type in ('service','classified','business','job')),
 target_id uuid not null, reporter_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('fraud','spam','prohibited','misleading','harassment','other')),
 details text check(details is null or length(trim(details))<=1000),
 status text not null default 'open' check(status in ('open','reviewing','actioned','dismissed')),
 resolution_note text, reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists marketplace_reports_admin_queue_idx on public.marketplace_reports(status,created_at) where status in ('open','reviewing');
create index if not exists marketplace_reports_reporter_idx on public.marketplace_reports(reporter_id,created_at desc);
create unique index if not exists marketplace_reports_one_open_per_reporter_target on public.marketplace_reports(target_type,target_id,reporter_id) where status in ('open','reviewing');
alter table public.marketplace_reports enable row level security;
drop policy if exists marketplace_reports_reporter_admin_read on public.marketplace_reports;
create policy marketplace_reports_reporter_admin_read on public.marketplace_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create or replace function public.submit_marketplace_report(p_target_type text,p_target_id uuid,p_reason text,p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_report_id uuid; v_owner_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true) then raise exception 'Active account required'; end if;
 if p_target_type not in ('service','classified','business','job') then raise exception 'Unsupported report target'; end if;
 if p_reason not in ('fraud','spam','prohibited','misleading','harassment','other') then raise exception 'Unsupported report reason'; end if;
 if p_details is not null and length(trim(p_details))>1000 then raise exception 'Report details must be 1000 characters or fewer'; end if;
 if p_target_type='service' then
  select seller_id into v_owner_id from public.products where id=p_target_id and delivery_type='service' and status='published';
 elsif p_target_type='classified' then
  select owner_id into v_owner_id from public.classified_listings where id=p_target_id and status='published';
 elsif p_target_type='business' then
  select b.owner_id into v_owner_id from public.business_directory_listings b join public.profiles owner on owner.id=b.owner_id
   where b.id=p_target_id and b.status='published' and owner.role='seller' and owner.is_active=true;
 else
  select employer_id into v_owner_id from public.job_posts where id=p_target_id and status='published' and (application_deadline is null or application_deadline>=current_date);
 end if;
 if v_owner_id is null then raise exception 'Published report target not found'; end if;
 if v_owner_id=auth.uid() then raise exception 'You cannot report your own listing'; end if;
 insert into public.marketplace_reports(target_type,target_id,reporter_id,reason,details)
 values(p_target_type,p_target_id,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v_report_id;
 return v_report_id;
end $$;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
create or replace function public.review_marketplace_report(p_report_id uuid,p_resolution text,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_resolution not in ('actioned','dismissed') then raise exception 'Unsupported report resolution'; end if;
 if length(trim(coalesce(p_note,'')))<5 or length(trim(p_note))>500 then raise exception 'A resolution note of 5 to 500 characters is required'; end if;
 select status into v_status from public.marketplace_reports where id=p_report_id for update;
 if not found or v_status not in ('open','reviewing') then raise exception 'Open marketplace report not found'; end if;
 update public.marketplace_reports set status=p_resolution,resolution_note=trim(p_note),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_report_id;
end $$;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
grant select on public.marketplace_reports to authenticated;
revoke insert,update,delete,truncate,references,trigger on public.marketplace_reports from anon,authenticated;
revoke all on public.marketplace_reports from anon;
revoke all on function public.submit_marketplace_report(text,uuid,text,text) from public,anon,service_role;
revoke all on function public.review_marketplace_report(uuid,text,text) from public,anon,service_role;
grant execute on function public.submit_marketplace_report(text,uuid,text,text) to authenticated;
grant execute on function public.review_marketplace_report(uuid,text,text) to authenticated;
create trigger marketplace_reports_updated_at before update on public.marketplace_reports for each row execute function public.set_updated_at();


-- Verified-customer service ratings: only completed, delivered and payment-verified services are eligible.
create table if not exists public.service_reviews (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete restrict,
 order_item_id uuid not null unique references public.order_items(id) on delete restrict,
 reviewer_id uuid references public.profiles(id) on delete set null,
 rating smallint not null check(rating between 1 and 5),
 review_text text not null check(length(trim(review_text)) between 10 and 2000),
 status text not null default 'pending_review' check(status in ('pending_review','published','rejected','hidden')),
 moderation_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists service_reviews_public_idx on public.service_reviews(product_id,status,created_at desc);
create index if not exists service_reviews_reviewer_idx on public.service_reviews(reviewer_id,created_at desc);
alter table public.service_reviews enable row level security;
drop policy if exists service_reviews_public_owner_admin_read on public.service_reviews;
create policy service_reviews_public_owner_admin_read on public.service_reviews for select to anon,authenticated
 using(status='published' or reviewer_id=(select auth.uid()) or public.is_admin());


create or replace function public.get_my_reviewable_service_items(p_product_id uuid)
returns table(order_item_id uuid,product_title text)
language sql stable security definer set search_path = ''
as $$
 select oi.id,oi.product_title_snapshot
 from public.order_items oi
 join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where o.customer_id=auth.uid() and o.status='completed'
  and p.id=p_product_id and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'))
  and not exists(select 1 from public.service_reviews sr where sr.order_item_id=oi.id)
 order by oi.created_at desc;
$$;
revoke all on function public.get_my_reviewable_service_items(uuid) from public,anon,service_role;
grant execute on function public.get_my_reviewable_service_items(uuid) to authenticated;

create or replace function public.submit_service_review(p_order_item_id uuid,p_rating integer,p_review_text text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_product uuid; v_order uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active=true) then raise exception 'Active customer account required'; end if;
 if p_rating not between 1 and 5 or length(trim(coalesce(p_review_text,''))) not between 10 and 2000 then raise exception 'A 1-5 rating and review of 10-2000 characters are required'; end if;
 select oi.product_id,oi.order_id into v_product,v_order
 from public.order_items oi join public.orders o on o.id=oi.order_id
 join public.products p on p.id=oi.product_id
 where oi.id=p_order_item_id and o.customer_id=auth.uid() and o.status='completed'
  and p.delivery_type='service' and p.status='published'
  and exists(select 1 from public.payment_records pr where pr.order_id=o.id and pr.status in ('verified','partially_refunded'))
  and exists(select 1 from public.service_delivery_events de where de.order_item_id=oi.id and de.event_type='completed')
  and not exists(select 1 from public.refund_requests rr where rr.order_id=o.id and rr.status in ('requested','approved','completed'));
 if v_product is null then raise exception 'Only completed, delivered, payment-verified services without an open or completed refund are reviewable'; end if;
 insert into public.service_reviews(product_id,order_item_id,reviewer_id,rating,review_text)
 values(v_product,p_order_item_id,auth.uid(),p_rating,trim(p_review_text)) returning id into v_id;
 return v_id;
end $$;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;

create or replace function public.review_service_rating(p_review_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_status text;
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Moderation note too long'; end if;
 if not p_approve and length(trim(coalesce(p_note,'')))<5 then raise exception 'A rejection reason of at least 5 characters is required'; end if;
 select status into v_status from public.service_reviews where id=p_review_id for update;
 if not found or v_status<>'pending_review' then raise exception 'Pending service review not found'; end if;
 if p_approve and not exists(select 1 from public.service_reviews sr join public.products p on p.id=sr.product_id join public.profiles seller on seller.id=p.seller_id where sr.id=p_review_id and p.status='published' and seller.role='seller' and seller.is_active=true) then raise exception 'Only reviews for active published service listings can be published'; end if;
 update public.service_reviews set status=case when p_approve then 'published' else 'rejected' end,
  moderation_note=case when p_approve then null else trim(p_note) end,
  reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now() where id=p_review_id;
end $$;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
grant select on public.service_reviews to anon,authenticated;
revoke insert,update,delete,truncate,references,trigger on public.service_reviews from anon,authenticated;
revoke all on function public.submit_service_review(uuid,integer,text) from public,anon,service_role;
revoke all on function public.review_service_rating(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.submit_service_review(uuid,integer,text) to authenticated;
grant execute on function public.review_service_rating(uuid,boolean,text) to authenticated;
create trigger service_reviews_updated_at before update on public.service_reviews for each row execute function public.set_updated_at();


-- Account erasure: retain moderation/audit rows without retaining the deleted user's free-text content.
create or replace function public.phase3_anonymize_deleted_profile_content()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
 update public.marketplace_reports set reporter_id=null,details=case when details is null then null else '[বিবরণ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' end,updated_at=now()
  where reporter_id=old.id;
 update public.marketplace_reports set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.service_reviews set reviewer_id=null,review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]',updated_at=now()
  where reviewer_id=old.id;
 update public.service_reviews set reviewed_by=null,updated_at=now() where reviewed_by=old.id;
 update public.job_applications set applicant_id=null,cover_note='Application content removed after account erasure.',contact_email='deleted@redacted.invalid',updated_at=now()
  where applicant_id=old.id;
 update public.business_leads set submitter_id=null,contact_name='Deleted account',contact_email='deleted@redacted.invalid',
  contact_phone=null,message='Lead content removed after account erasure.',updated_at=now() where submitter_id=old.id;
 update public.classified_listings set owner_id=null,status='archived',title='Removed listing',
  description='Content removed after account erasure.',category='archived',district='Removed',price_minor=null,
  price_negotiable=false,moderation_note=null,published_at=null,updated_at=now() where owner_id=old.id;
 update public.business_directory_listings set owner_id=null,status='archived',business_name='Removed business',
  category='archived',description='Content removed after account erasure.',district='Removed',address=null,
  public_phone=null,public_email=null,website_url=null,verified_at=null,moderation_note=null,published_at=null,updated_at=now()
  where owner_id=old.id;
 update public.job_posts set employer_id=null,status='archived',title='Archived job post',
  description='Content removed after account erasure.',district=null,salary_min_minor=null,salary_max_minor=null,
  application_deadline=null,moderation_note=null,published_at=null,business_listing_id=null,updated_at=now()
  where employer_id=old.id;
 return old;
end $$;
revoke all on function public.phase3_anonymize_deleted_profile_content() from public,anon,authenticated,service_role;
drop trigger if exists phase3_anonymize_deleted_profile_content on public.profiles;
create trigger phase3_anonymize_deleted_profile_content before delete on public.profiles
for each row execute function public.phase3_anonymize_deleted_profile_content();
create trigger phase3_anonymize_updated_profile_content after update of display_name on public.profiles
for each row when (new.display_name='Deleted account' and old.display_name is distinct from new.display_name)
execute function public.phase3_anonymize_deleted_profile_content();

commit;
