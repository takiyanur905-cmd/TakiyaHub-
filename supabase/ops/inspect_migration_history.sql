-- TakiyaHub: READ-ONLY applied migration history inspection.
-- Run against the correct Supabase project in SQL Editor.
-- SELECT only; no schema or data changes.
-- If this relation is missing or access is denied, stop and investigate.
select to_jsonb(m) as migration_record
from supabase_migrations.schema_migrations as m
order by to_jsonb(m)->>'version';
