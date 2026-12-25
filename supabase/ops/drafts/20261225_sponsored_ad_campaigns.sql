-- Draft-only sponsored marketplace campaigns. No client-side payment or impression tracking.
begin;

create table if not exists public.sponsored_ad_plans (
  code text primary key check (code in ('home_banner_7d','catalog_featured_7d')),
  label text not null check (length(trim(label)) between 3 and 100),
  placement_code text not null check (placement_code in ('home_banner','catalog_featured')),
  duration_days integer not null check (duration_days between 1 and 30),
  amount_minor bigint not null default 0 check (amount_minor between 0 and 9000000000000000),
  currency text not null default 'BDT' check (currency='BDT'),
  is_active boolean not null default false,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now(),
  check (not is_active or amount_minor>0)
);
insert into public.sponsored_ad_plans(code,label,placement_code,duration_days,amount_minor,currency,is_active)
values
 ('home_banner_7d','Homepage sponsored banner · 7 days','home_banner',7,0,'BDT',false),
 ('catalog_featured_7d','Featured catalogue placement · 7 days','catalog_featured',7,0,'BDT',false)
on conflict(code) do nothing;

create table if not exists public.sponsored_ad_campaigns (
  id uuid primary key default gen_random_uuid(),
  advertiser_id uuid not null references public.profiles(id) on delete restrict,
  product_id uuid not null references public.products(id) on delete restrict,
  plan_code text not null references public.sponsored_ad_plans(code) on update restrict on delete restrict,
  placement_code text not null check (placement_code in ('home_banner','catalog_featured')),
  plan_label_snapshot text not null,
  duration_days integer not null check (duration_days between 1 and 30),
  headline text not null check (length(trim(headline)) between 3 and 100),
  body_text text not null check (length(trim(body_text)) between 10 and 240),
  amount_minor bigint not null check (amount_minor between 1 and 9000000000000000),
  currency text not null check (currency='BDT'),
  review_status text not null default 'pending_review' check (review_status in ('pending_review','approved','rejected')),
  review_note text,
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  payment_status text not null default 'pending_payment' check (payment_status in ('pending_payment','paid')),
  provider text,
  provider_reference text,
  paid_at timestamptz,
  starts_at timestamptz,
  expires_at timestamptz,
  idempotency_key uuid not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(advertiser_id,idempotency_key),
  unique(provider,provider_reference),
  check ((provider is null)=(provider_reference is null)),
  check (
    (payment_status='pending_payment' and provider is null and paid_at is null and starts_at is null and expires_at is null)
    or (payment_status='paid' and provider is not null and paid_at is not null and starts_at is not null and expires_at is not null)
  )
);
create index if not exists sponsored_ad_campaign_owner_idx
  on public.sponsored_ad_campaigns(advertiser_id,created_at desc);
create index if not exists sponsored_ad_campaign_public_idx
  on public.sponsored_ad_campaigns(review_status,payment_status,starts_at,expires_at,placement_code);

alter table public.sponsored_ad_plans enable row level security;
alter table public.sponsored_ad_campaigns enable row level security;
revoke all on public.sponsored_ad_plans from public,anon,authenticated;
revoke all on public.sponsored_ad_campaigns from public,anon,authenticated;
grant select on public.sponsored_ad_plans to anon,authenticated;
grant select on public.sponsored_ad_campaigns to authenticated;

drop policy if exists sponsored_ad_plans_active_read on public.sponsored_ad_plans;
create policy sponsored_ad_plans_active_read on public.sponsored_ad_plans
for select to anon using (is_active=true);
drop policy if exists sponsored_ad_plans_authenticated_read on public.sponsored_ad_plans;
create policy sponsored_ad_plans_authenticated_read on public.sponsored_ad_plans
for select to authenticated using (is_active=true or public.is_admin());
drop policy if exists sponsored_ad_campaign_owner_admin_read on public.sponsored_ad_campaigns;
create policy sponsored_ad_campaign_owner_admin_read on public.sponsored_ad_campaigns
for select to authenticated using (advertiser_id=(select auth.uid()) or public.is_admin());

create or replace view public.sponsored_ad_inventory
with (security_barrier=true) as
select c.id as campaign_id,c.placement_code,c.headline,c.body_text,
       p.id as product_id,p.title as product_title,p.slug as product_slug,
       c.starts_at,c.expires_at
from public.sponsored_ad_campaigns c
join public.products p on p.id=c.product_id
join public.profiles seller on seller.id=p.seller_id
where c.review_status='approved' and c.payment_status='paid'
  and c.starts_at<=now() and c.expires_at>now()
  and p.status='published' and seller.is_active=true and seller.role='seller';
grant select on public.sponsored_ad_inventory to anon,authenticated;

create or replace function public.manage_sponsored_ad_plan(
 p_code text,p_label text,p_placement_code text,p_duration_days integer,p_amount_minor bigint,p_is_active boolean
) returns void language plpgsql security definer set search_path=''
as $$
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_code is null or p_code not in ('home_banner_7d','catalog_featured_7d') then raise exception 'Unsupported sponsored ad plan'; end if;
 if length(trim(coalesce(p_label,''))) not between 3 and 100 then raise exception 'Invalid plan label'; end if;
 if p_placement_code is null or p_placement_code not in ('home_banner','catalog_featured') then raise exception 'Invalid placement'; end if;
 if (p_code='home_banner_7d' and p_placement_code<>'home_banner') or (p_code='catalog_featured_7d' and p_placement_code<>'catalog_featured') then raise exception 'Placement does not match sponsored plan'; end if;
 if p_duration_days is distinct from 7 then raise exception 'This sponsored plan must remain a seven-day placement'; end if;
 if p_amount_minor is null or p_amount_minor not between 0 and 9000000000000000 then raise exception 'Invalid BDT price'; end if;
 if p_is_active is null or (p_is_active and p_amount_minor=0) then raise exception 'Active sponsored plan requires a positive price'; end if;
 insert into public.sponsored_ad_plans(code,label,placement_code,duration_days,amount_minor,currency,is_active,updated_by,updated_at)
 values(p_code,trim(p_label),p_placement_code,p_duration_days,p_amount_minor,'BDT',p_is_active,auth.uid(),now())
 on conflict(code) do update set label=excluded.label,placement_code=excluded.placement_code,
 duration_days=excluded.duration_days,amount_minor=excluded.amount_minor,is_active=excluded.is_active,
 updated_by=auth.uid(),updated_at=now();
end $$;
revoke all on function public.manage_sponsored_ad_plan(text,text,text,integer,bigint,boolean) from public,anon;
grant execute on function public.manage_sponsored_ad_plan(text,text,text,integer,bigint,boolean) to authenticated;

create or replace function public.request_sponsored_ad_campaign(
 p_product_id uuid,p_plan_code text,p_headline text,p_body_text text,p_idempotency_key uuid
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_plan public.sponsored_ad_plans%rowtype; v_existing public.sponsored_ad_campaigns%rowtype;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and role='seller' and is_active=true) then
  raise exception 'Active approved seller required';
 end if;
 if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
 if length(trim(coalesce(p_headline,''))) not between 3 and 100
    or length(trim(coalesce(p_body_text,''))) not between 10 and 240 then raise exception 'Invalid sponsored creative'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text,0));
 select * into v_existing from public.sponsored_ad_campaigns
  where advertiser_id=auth.uid() and idempotency_key=p_idempotency_key;
 if found then
  if v_existing.product_id is distinct from p_product_id or v_existing.plan_code is distinct from p_plan_code
     or v_existing.headline is distinct from trim(p_headline) or v_existing.body_text is distinct from trim(p_body_text) then
   raise exception 'Idempotency key was already used for a different campaign';
  end if;
  return v_existing.id;
 end if;
 select * into v_plan from public.sponsored_ad_plans where code=p_plan_code and is_active=true;
 if not found or v_plan.amount_minor<=0 then raise exception 'Sponsored ad plan is not available'; end if;
 if not exists(select 1 from public.products p where p.id=p_product_id and p.seller_id=auth.uid() and p.status='published') then
  raise exception 'Only your published product can be sponsored';
 end if;
 insert into public.sponsored_ad_campaigns(
  advertiser_id,product_id,plan_code,placement_code,plan_label_snapshot,duration_days,
  headline,body_text,amount_minor,currency,idempotency_key
 ) values(auth.uid(),p_product_id,v_plan.code,v_plan.placement_code,v_plan.label,v_plan.duration_days,
 trim(p_headline),trim(p_body_text),v_plan.amount_minor,'BDT',p_idempotency_key)
 returning id into v_id;
 return v_id;
end $$;
revoke all on function public.request_sponsored_ad_campaign(uuid,text,text,text,uuid) from public,anon;
grant execute on function public.request_sponsored_ad_campaign(uuid,text,text,text,uuid) to authenticated;

create or replace function public.review_sponsored_ad_campaign(p_campaign_id uuid,p_approve boolean,p_note text default null)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if not public.is_admin() then raise exception 'Admin permission required'; end if;
 if p_note is not null and length(trim(p_note))>500 then raise exception 'Review note too long'; end if;
 if p_approve is null then raise exception 'Review decision required'; end if;
 update public.sponsored_ad_campaigns
 set review_status=case when p_approve then 'approved' else 'rejected' end,
     review_note=nullif(trim(coalesce(p_note,'')),''),reviewed_by=auth.uid(),reviewed_at=now(),updated_at=now()
 where id=p_campaign_id and review_status='pending_review';
 if not found then raise exception 'Pending sponsored campaign not found'; end if;
end $$;
revoke all on function public.review_sponsored_ad_campaign(uuid,boolean,text) from public,anon;
grant execute on function public.review_sponsored_ad_campaign(uuid,boolean,text) to authenticated;

create or replace function public.record_sponsored_ad_payment(
 p_campaign_id uuid,p_provider text,p_provider_reference text,p_amount_minor bigint
) returns void language plpgsql security definer set search_path=''
as $$
declare v_campaign public.sponsored_ad_campaigns%rowtype;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Verified payment service required'; end if;
 if length(trim(coalesce(p_provider,''))) not between 2 and 40
    or length(trim(coalesce(p_provider_reference,''))) not between 4 and 160 then raise exception 'Invalid payment evidence'; end if;
 select * into v_campaign from public.sponsored_ad_campaigns where id=p_campaign_id for update;
 if not found then raise exception 'Sponsored campaign not found'; end if;
 if v_campaign.review_status is distinct from 'approved' then raise exception 'Campaign must be approved before payment can be recorded'; end if;
 if v_campaign.payment_status='paid' then
  if v_campaign.provider=p_provider and v_campaign.provider_reference=p_provider_reference and v_campaign.amount_minor=p_amount_minor then return; end if;
  raise exception 'Campaign already has different payment evidence';
 end if;
 if p_amount_minor is distinct from v_campaign.amount_minor then raise exception 'Payment amount does not match campaign price snapshot'; end if;
 update public.sponsored_ad_campaigns
 set payment_status='paid',provider=trim(p_provider),provider_reference=trim(p_provider_reference),
     paid_at=now(),starts_at=now(),expires_at=now()+make_interval(days=>duration_days),updated_at=now()
 where id=p_campaign_id;
end $$;
revoke all on function public.record_sponsored_ad_payment(uuid,text,text,bigint) from public,anon,authenticated;
grant execute on function public.record_sponsored_ad_payment(uuid,text,text,bigint) to service_role;

commit;
