-- Privacy-conscious, approximate site usage metrics.
-- Stores random browser IDs only; no IP address, email, phone, or account ID.
-- Raw visit-ingest rows are deleted by an internal trigger in the same transaction.
create table if not exists public.site_usage_ingest (
  event_id uuid primary key default gen_random_uuid(),
  visitor_id uuid not null,
  visit_date date not null default ((now() at time zone 'Asia/Dhaka')::date)
);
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
create table if not exists public.site_usage_unique_visitors (
  visitor_id uuid primary key,
  first_seen_at timestamptz not null default now()
);
create table if not exists public.site_usage_totals (
  id smallint primary key check (id = 1),
  total_visits bigint not null default 0 check (total_visits >= 0),
  unique_visitors bigint not null default 0 check (unique_visitors >= 0),
  updated_at timestamptz not null default now()
);
insert into public.site_usage_totals(id,total_visits,unique_visitors)
values (1,0,0) on conflict (id) do nothing;

alter table public.site_usage_ingest enable row level security;
alter table public.site_usage_daily enable row level security;
alter table public.site_usage_visitors enable row level security;
alter table public.site_usage_unique_visitors enable row level security;
alter table public.site_usage_totals enable row level security;
revoke all on table public.site_usage_ingest, public.site_usage_daily,
  public.site_usage_visitors, public.site_usage_unique_visitors,
  public.site_usage_totals from public, anon, authenticated;

create policy site_usage_ingest_insert on public.site_usage_ingest
for insert to anon, authenticated
with check (
  visitor_id is not null
  and visit_date = ((pg_catalog.now() at time zone 'Asia/Dhaka')::date)
);
create policy site_usage_daily_admin_read on public.site_usage_daily
for select to authenticated
using (exists (select 1 from public.profiles p where p.id=auth.uid() and p.role='admin' and p.is_active=true));
create policy site_usage_visitors_admin_read on public.site_usage_visitors
for select to authenticated
using (exists (select 1 from public.profiles p where p.id=auth.uid() and p.role='admin' and p.is_active=true));
create policy site_usage_totals_admin_read on public.site_usage_totals
for select to authenticated
using (exists (select 1 from public.profiles p where p.id=auth.uid() and p.role='admin' and p.is_active=true));

grant insert on table public.site_usage_ingest to anon, authenticated;
grant select on table public.site_usage_daily, public.site_usage_visitors,
  public.site_usage_totals to authenticated;

-- Trigger-only writer: never grant EXECUTE to browser roles.
create or replace function public.process_site_usage_event()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_new_daily boolean;
  v_new_all_time boolean;
begin
  insert into public.site_usage_visitors(visit_date,visitor_id)
  values (new.visit_date,new.visitor_id)
  on conflict (visit_date,visitor_id) do nothing;
  v_new_daily := found;

  insert into public.site_usage_unique_visitors(visitor_id)
  values (new.visitor_id)
  on conflict (visitor_id) do nothing;
  v_new_all_time := found;

  insert into public.site_usage_daily(visit_date,visits,unique_visitors)
  values (new.visit_date,1,case when v_new_daily then 1 else 0 end)
  on conflict (visit_date) do update
    set visits=public.site_usage_daily.visits+1,
        unique_visitors=public.site_usage_daily.unique_visitors+case when v_new_daily then 1 else 0 end,
        updated_at=pg_catalog.now();

  insert into public.site_usage_totals(id,total_visits,unique_visitors)
  values (1,1,case when v_new_all_time then 1 else 0 end)
  on conflict (id) do update
    set total_visits=public.site_usage_totals.total_visits+1,
        unique_visitors=public.site_usage_totals.unique_visitors+case when v_new_all_time then 1 else 0 end,
        updated_at=pg_catalog.now();

  delete from public.site_usage_ingest where event_id=new.event_id;
  return null;
end;
$$;
revoke all on function public.process_site_usage_event() from public, anon, authenticated;
create trigger site_usage_ingest_after_insert
after insert on public.site_usage_ingest
for each row execute function public.process_site_usage_event();

-- Invoker RPC: INSERT is constrained by table grants and RLS, not SECURITY DEFINER.
create or replace function public.record_site_visit(p_visitor_id uuid)
returns void
language plpgsql set search_path = ''
as $$
declare
  v_today date := (pg_catalog.now() at time zone 'Asia/Dhaka')::date;
begin
  if p_visitor_id is null then raise exception 'A browser visitor identifier is required'; end if;
  insert into public.site_usage_ingest(visitor_id,visit_date) values (p_visitor_id,v_today);
end;
$$;
revoke all on function public.record_site_visit(uuid) from public;
grant execute on function public.record_site_visit(uuid) to anon, authenticated;

-- Invoker RPC: RLS on the aggregate tables permits reads only for active Admins.
create or replace function public.get_site_usage_stats()
returns table (
  total_visits bigint,
  unique_visitors bigint,
  visits_today bigint,
  unique_visitors_today bigint,
  visits_last_7_days bigint,
  unique_visitors_last_7_days bigint
)
language plpgsql set search_path = ''
as $$
declare
  v_today date := (pg_catalog.now() at time zone 'Asia/Dhaka')::date;
begin
  if not exists (
    select 1 from public.profiles p
    where p.id=auth.uid() and p.role='admin' and p.is_active=true
  ) then raise exception 'Admin access required'; end if;
  return query
  select
    coalesce((select t.total_visits from public.site_usage_totals t where t.id=1),0)::bigint,
    coalesce((select t.unique_visitors from public.site_usage_totals t where t.id=1),0)::bigint,
    coalesce((select d.visits from public.site_usage_daily d where d.visit_date=v_today),0)::bigint,
    coalesce((select d.unique_visitors from public.site_usage_daily d where d.visit_date=v_today),0)::bigint,
    coalesce((select pg_catalog.sum(d.visits) from public.site_usage_daily d where d.visit_date>=v_today-6),0)::bigint,
    (select pg_catalog.count(distinct v.visitor_id) from public.site_usage_visitors v where v.visit_date>=v_today-6)::bigint;
end;
$$;
revoke all on function public.get_site_usage_stats() from public, anon;
grant execute on function public.get_site_usage_stats() to authenticated;
