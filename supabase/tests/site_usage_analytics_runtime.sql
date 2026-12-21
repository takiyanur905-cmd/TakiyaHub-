\set ON_ERROR_STOP on
-- Runtime tests execute only against the disposable full-schema CI database.
insert into auth.users(id) values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002')
on conflict (id) do nothing;
insert into public.profiles(id,display_name,role,is_active) values
 ('10000000-0000-4000-8000-000000000001','Analytics Admin','admin',true),
 ('10000000-0000-4000-8000-000000000002','Analytics Customer','customer',true)
on conflict (id) do update set role=excluded.role,is_active=excluded.is_active;

do $$
begin
  if has_table_privilege('anon','public.site_usage_daily','select')
     or has_table_privilege('anon','public.site_usage_visitors','select')
     or has_table_privilege('authenticated','public.site_usage_unique_visitors','select') then
    raise exception 'Browser roles must not read private analytics storage';
  end if;
  if not has_table_privilege('anon','public.site_usage_ingest','insert')
     or has_table_privilege('anon','public.site_usage_ingest','select') then
    raise exception 'Anonymous analytics ingest must be insert-only';
  end if;
  if has_function_privilege('anon','public.get_site_usage_stats()','execute')
     or has_function_privilege('anon','public.process_site_usage_event()','execute')
     or has_function_privilege('authenticated','public.process_site_usage_event()','execute') then
    raise exception 'Admin stats or trigger-only writer has excessive execute grants';
  end if;
  if not has_function_privilege('anon','public.record_site_visit(uuid)','execute') then
    raise exception 'Anonymous visit recording must be allowed';
  end if;
end $$;

set role anon;
select public.record_site_visit('20000000-0000-4000-8000-000000000001');
select public.record_site_visit('20000000-0000-4000-8000-000000000001');
select public.record_site_visit('20000000-0000-4000-8000-000000000002');
reset role;

do $$
begin
  if (select count(*) from public.site_usage_ingest) <> 0 then
    raise exception 'Raw ingest events must be deleted in the trigger transaction';
  end if;
end $$;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',false);
set role authenticated;
do $$
declare s record;
begin
  select * into s from public.get_site_usage_stats();
  if s.total_visits<>3 or s.unique_visitors<>2
     or s.visits_today<>3 or s.unique_visitors_today<>2
     or s.visits_last_7_days<>3 or s.unique_visitors_last_7_days<>2 then
    raise exception 'Unexpected analytics counters: %',row_to_json(s);
  end if;
end $$;
reset role;

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',false);
set role authenticated;
do $$
begin
  begin
    perform * from public.get_site_usage_stats();
    raise exception 'Customer unexpectedly accessed admin analytics';
  exception when others then
    if sqlerrm<>'Admin access required' then raise; end if;
  end;
end $$;
reset role;
select 'site usage analytics runtime tests passed' as result;
