-- Draft-only Sponsored Promotion request/quote workflow.
-- Request, payment and publication flags are structurally disabled.
begin;

create table if not exists public.sponsored_campaign_config (
  singleton boolean primary key default true check (singleton=true),
  request_enabled boolean not null default false check (request_enabled=false),
  payment_enabled boolean not null default false check (payment_enabled=false),
  publish_enabled boolean not null default false check (publish_enabled=false),
  updated_at timestamptz not null default now()
);
insert into public.sponsored_campaign_config(singleton,request_enabled,payment_enabled,publish_enabled)
values(true,false,false,false)
on conflict(singleton) do nothing;

create table if not exists public.sponsored_campaign_requests (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete restrict,
  campaign_name text not null check (length(trim(campaign_name)) between 3 and 120),
  placement_code text not null
    check (placement_code in ('home_top','market_inline','service_inline','classified_inline','directory_featured')),
  headline text not null check (length(trim(headline)) between 3 and 120),
  body text not null check (length(trim(body)) between 10 and 1000),
  destination_url text not null check (destination_url ~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)'),
  creative_url text check (creative_url is null or creative_url ~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)'),
  requested_duration_days integer not null check (requested_duration_days between 1 and 30),
  quoted_amount_minor bigint check (quoted_amount_minor is null or quoted_amount_minor>0),
  currency text not null default 'BDT' check (currency='BDT'),
  status text not null default 'pending_review'
    check (status in ('pending_review','quoted','rejected','cancelled')),
  admin_note text,
  is_enabled boolean not null default false check (is_enabled=false),
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((status='quoted')=(quoted_amount_minor is not null)),
  check (admin_note is null or length(admin_note)<=1000)
);

alter table public.sponsored_campaign_config enable row level security;
alter table public.sponsored_campaign_requests enable row level security;
revoke all on public.sponsored_campaign_config from public,anon,authenticated;
revoke all on public.sponsored_campaign_requests from public,anon,authenticated;
grant select(singleton,request_enabled,payment_enabled,publish_enabled,updated_at)
  on public.sponsored_campaign_config to authenticated;
grant select(id,owner_id,campaign_name,placement_code,headline,body,destination_url,creative_url,
             requested_duration_days,quoted_amount_minor,currency,status,admin_note,is_enabled,reviewed_at,created_at,updated_at)
  on public.sponsored_campaign_requests to authenticated;

drop policy if exists sponsored_campaign_config_admin_read on public.sponsored_campaign_config;
create policy sponsored_campaign_config_admin_read on public.sponsored_campaign_config
for select to authenticated using (public.is_admin());
drop policy if exists sponsored_campaign_owner_admin_read on public.sponsored_campaign_requests;
create policy sponsored_campaign_owner_admin_read on public.sponsored_campaign_requests
for select to authenticated using (owner_id=auth.uid() or public.is_admin());

create or replace function public.submit_sponsored_campaign(
  p_campaign_name text,
  p_placement_code text,
  p_headline text,
  p_body text,
  p_destination_url text,
  p_creative_url text,
  p_requested_duration_days integer
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_config public.sponsored_campaign_config%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_config from public.sponsored_campaign_config where singleton=true;
  if not found or not v_config.request_enabled or not v_config.payment_enabled or not v_config.publish_enabled then
    raise exception 'Sponsored campaign requests are disabled pending payment and publication release approval';
  end if;
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active=true) then
    raise exception 'Active account required';
  end if;
  if p_campaign_name is null or length(trim(p_campaign_name)) not between 3 and 120 then
    raise exception 'Campaign name must be 3–120 characters';
  end if;
  if p_placement_code is null or p_placement_code not in ('home_top','market_inline','service_inline','classified_inline','directory_featured') then
    raise exception 'Invalid sponsored placement';
  end if;
  if p_headline is null or length(trim(p_headline)) not between 3 and 120 then
    raise exception 'Campaign headline must be 3–120 characters';
  end if;
  if p_body is null or length(trim(p_body)) not between 10 and 1000 then
    raise exception 'Campaign description must be 10–1000 characters';
  end if;
  if p_destination_url is null or p_destination_url !~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)' then
    raise exception 'Campaign destination must be HTTPS';
  end if;
  if p_creative_url is not null and p_creative_url !~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)' then
    raise exception 'Creative URL must be HTTPS';
  end if;
  if p_requested_duration_days is null or p_requested_duration_days not between 1 and 30 then
    raise exception 'Campaign duration must be 1–30 days';
  end if;
  insert into public.sponsored_campaign_requests(
    owner_id,campaign_name,placement_code,headline,body,destination_url,creative_url,requested_duration_days,status,is_enabled
  ) values (
    auth.uid(),trim(p_campaign_name),p_placement_code,trim(p_headline),trim(p_body),p_destination_url,p_creative_url,p_requested_duration_days,'pending_review',false
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.submit_sponsored_campaign(text,text,text,text,text,text,integer) from public,anon,service_role;
grant execute on function public.submit_sponsored_campaign(text,text,text,text,text,text,integer) to authenticated;

create or replace function public.review_sponsored_campaign(
  p_campaign_id uuid,
  p_decision text,
  p_quoted_amount_minor bigint,
  p_admin_note text
) returns text
language plpgsql security definer set search_path = ''
as $$
declare v_campaign public.sponsored_campaign_requests%rowtype; v_status text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_decision is null or p_decision not in ('quote','reject') then raise exception 'Decision must be quote or reject'; end if;
  if p_admin_note is not null and length(p_admin_note)>1000 then raise exception 'Admin note is too long'; end if;
  if p_decision='quote' and (p_quoted_amount_minor is null or p_quoted_amount_minor<=0) then
    raise exception 'A positive BDT quote is required';
  end if;
  if p_decision='reject' and p_quoted_amount_minor is not null then
    raise exception 'Rejected campaign cannot retain a quote';
  end if;
  select * into v_campaign from public.sponsored_campaign_requests where id=p_campaign_id for update;
  if not found then raise exception 'Sponsored campaign request not found'; end if;
  if v_campaign.status not in ('pending_review','quoted') then raise exception 'Campaign is not reviewable'; end if;
  v_status:=case when p_decision='quote' then 'quoted' else 'rejected' end;
  update public.sponsored_campaign_requests
     set status=v_status,
         quoted_amount_minor=case when p_decision='quote' then p_quoted_amount_minor else null end,
         admin_note=nullif(trim(coalesce(p_admin_note,'')),''),
         is_enabled=false,
         reviewed_by=auth.uid(),
         reviewed_at=now(),
         updated_at=now()
   where id=p_campaign_id;
  return v_status;
end $$;
revoke all on function public.review_sponsored_campaign(uuid,text,bigint,text) from public,anon,service_role;
grant execute on function public.review_sponsored_campaign(uuid,text,bigint,text) to authenticated;

drop trigger if exists sponsored_campaign_requests_updated_at on public.sponsored_campaign_requests;
create trigger sponsored_campaign_requests_updated_at before update on public.sponsored_campaign_requests
for each row execute function public.set_updated_at();

commit;
