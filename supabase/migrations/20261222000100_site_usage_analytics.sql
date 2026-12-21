-- Privacy-conscious, approximate site usage metrics.
-- Tracks anonymous browser IDs only; no IP address, email, phone, or account ID.
-- Apply only after reviewing migration history on an isolated environment.
create table if not exists public.site_usage_daily (
  visit_date date primary key,
  visits bigint not null default 0 check (visits >= 0),
  unique_visitors bigint not null default 0 check (unique_visitors >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.site_usage_visitors (
  visit_date date not null,
  visitor_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (visit_date, visitor_id)
);
alter table public.site_usage_daily enable row level security;
alter table public.site_usage_visitors enable row level security;
revoke all on table public.site_usage_daily, public.site_usage_visitors from public, anon, authenticated;

create or replace function public.record_site_visit(p_visitor_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_today date := (pg_catalog.now() at time zone 'Asia/Dhaka')::date;
  v_new_visitor boolean;
begin
  if p_visitor_id is null then raise exception 'A browser visitor identifier is required'; end if;
  insert into public.site_usage_visitors(visit_date, visitor_id)
  values (v_today, p_visitor_id)
  on conflict (visit_date, visitor_id) do nothing;
  v_new_visitor := found;
  insert into public.site_usage_daily(visit_date, visits, unique_visitors)
  values (v_today, 1, case when v_new_visitor then 1 else 0 end)
  on conflict (visit_date) do update
    set visits = public.site_usage_daily.visits + 1,
        unique_visitors = public.site_usage_daily.unique_visitors + case when v_new_visitor then 1 else 0 end,
        updated_at = pg_catalog.now();
end;
$$;
revoke all on function public.record_site_visit(uuid) from public;
grant execute on function public.record_site_visit(uuid) to anon, authenticated;

create or replace function public.get_site_usage_stats()
returns table (
  total_visits bigint,
  unique_visitors bigint,
  visits_today bigint,
  unique_visitors_today bigint,
  visits_last_7_days bigint,
  unique_visitors_last_7_days bigint
)
language plpgsql security definer set search_path = ''
as $$
declare
  v_today date := (pg_catalog.now() at time zone 'Asia/Dhaka')::date;
begin
  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'admin' and p.is_active = true
  ) then raise exception 'Admin access required'; end if;
  return query
  select
    coalesce((select pg_catalog.sum(d.visits) from public.site_usage_daily d), 0)::bigint,
    (select pg_catalog.count(distinct v.visitor_id) from public.site_usage_visitors v)::bigint,
    coalesce((select pg_catalog.sum(d.visits) from public.site_usage_daily d where d.visit_date = v_today), 0)::bigint,
    (select pg_catalog.count(*) from public.site_usage_visitors v where v.visit_date = v_today)::bigint,
    coalesce((select pg_catalog.sum(d.visits) from public.site_usage_daily d where d.visit_date >= v_today - 6), 0)::bigint,
    (select pg_catalog.count(distinct v.visitor_id) from public.site_usage_visitors v where v.visit_date >= v_today - 6)::bigint;
end;
$$;
revoke all on function public.get_site_usage_stats() from public, anon;
grant execute on function public.get_site_usage_stats() to authenticated;
