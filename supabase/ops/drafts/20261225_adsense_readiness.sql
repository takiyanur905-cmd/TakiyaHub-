-- Draft-only AdSense readiness registry. No ad tags, requests, impressions or clicks are enabled.
begin;

create table if not exists public.ad_publisher_readiness (
  singleton boolean primary key default true check (singleton=true),
  publisher_id text check (publisher_id is null or publisher_id ~ '^pub-[0-9]{16}$'),
  site_review_status text not null default 'not_submitted'
    check (site_review_status in ('not_submitted','under_review','approved','rejected')),
  consent_status text not null default 'not_configured'
    check (consent_status in ('not_configured','certified_cmp_ready')),
  ads_enabled boolean not null default false check (ads_enabled=false),
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now(),
  check (site_review_status<>'approved' or publisher_id is not null)
);

insert into public.ad_publisher_readiness(singleton,publisher_id,site_review_status,consent_status,ads_enabled)
values(true,null,'not_submitted','not_configured',false)
on conflict(singleton) do nothing;

create table if not exists public.ad_placements (
  placement_code text primary key
    check (placement_code in ('home_top','market_inline','service_inline','classified_inline')),
  page_type text not null check (page_type in ('home','market','services','classifieds')),
  position_label text not null check (length(trim(position_label)) between 3 and 80),
  is_enabled boolean not null default false check (is_enabled=false),
  created_at timestamptz not null default now()
);

insert into public.ad_placements(placement_code,page_type,position_label,is_enabled)
values
 ('home_top','home','Below home introduction',false),
 ('market_inline','market','Between catalogue sections',false),
 ('service_inline','services','Below service introduction',false),
 ('classified_inline','classifieds','Below classified introduction',false)
on conflict(placement_code) do nothing;

alter table public.ad_publisher_readiness enable row level security;
alter table public.ad_placements enable row level security;
revoke all on public.ad_publisher_readiness from public,anon,authenticated;
revoke all on public.ad_placements from public,anon,authenticated;
grant select(singleton,publisher_id,site_review_status,consent_status,ads_enabled,updated_at)
  on public.ad_publisher_readiness to authenticated;
grant select(placement_code,page_type,position_label,is_enabled)
  on public.ad_placements to authenticated;

drop policy if exists ad_publisher_readiness_admin_read on public.ad_publisher_readiness;
create policy ad_publisher_readiness_admin_read on public.ad_publisher_readiness
for select to authenticated using (public.is_admin());
drop policy if exists ad_placements_admin_read on public.ad_placements;
create policy ad_placements_admin_read on public.ad_placements
for select to authenticated using (public.is_admin());

create or replace function public.manage_adsense_readiness(
  p_publisher_id text,
  p_site_review_status text,
  p_consent_status text
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_publisher text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  v_publisher:=nullif(trim(coalesce(p_publisher_id,'')),'');
  if v_publisher is not null and v_publisher !~ '^pub-[0-9]{16}$' then
    raise exception 'Publisher ID must use the format pub- followed by 16 digits';
  end if;
  if p_site_review_status is null or p_site_review_status not in ('not_submitted','under_review','approved','rejected') then
    raise exception 'Invalid AdSense site review status';
  end if;
  if p_consent_status is null or p_consent_status not in ('not_configured','certified_cmp_ready') then
    raise exception 'Invalid consent readiness status';
  end if;
  if p_site_review_status='approved' and v_publisher is null then
    raise exception 'Approved AdSense site requires a real publisher ID';
  end if;
  update public.ad_publisher_readiness
     set publisher_id=v_publisher,
         site_review_status=p_site_review_status,
         consent_status=p_consent_status,
         ads_enabled=false,
         updated_by=auth.uid(),
         updated_at=now()
   where singleton=true;
  if not found then raise exception 'AdSense readiness row is missing'; end if;
end $$;
revoke all on function public.manage_adsense_readiness(text,text,text) from public,anon,service_role;
grant execute on function public.manage_adsense_readiness(text,text,text) to authenticated;

drop trigger if exists ad_publisher_readiness_updated_at on public.ad_publisher_readiness;
create trigger ad_publisher_readiness_updated_at before update on public.ad_publisher_readiness
for each row execute function public.set_updated_at();

commit;
