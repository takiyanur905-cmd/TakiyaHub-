\set ON_ERROR_STOP on
-- Execute after the Phase 3 base migration and the Phase 3 FK-index migration.
begin;

do $$
declare
  v_expected record;
  v_index regclass;
  v_valid boolean;
  v_definition text;
  v_predicate text;
begin
  for v_expected in
    select * from (values
      ('job_posts_business_listing_id_idx','public.job_posts','business_listing_id'),
      ('marketplace_reports_reviewed_by_idx','public.marketplace_reports','reviewed_by'),
      ('service_reviews_reviewed_by_idx','public.service_reviews','reviewed_by')
    ) as expected(index_name,table_name,column_name)
  loop
    select i.indexrelid::regclass, i.indisvalid,
           pg_get_indexdef(i.indexrelid), pg_get_expr(i.indpred,i.indrelid)
      into v_index,v_valid,v_definition,v_predicate
    from pg_index i
    where i.indexrelid=to_regclass('public.'||v_expected.index_name)
      and i.indrelid=to_regclass(v_expected.table_name);

    if not found or v_index is null or v_valid is distinct from true
       or v_predicate is not null
       or position('('||v_expected.column_name||')' in v_definition)=0 then
      raise exception 'Missing/invalid full foreign-key index % on %.%',
        v_expected.index_name,v_expected.table_name,v_expected.column_name;
    end if;
  end loop;
end $$;

rollback;
