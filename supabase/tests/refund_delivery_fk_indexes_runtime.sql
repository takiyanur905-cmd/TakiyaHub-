\set ON_ERROR_STOP on
-- All eight FK indexes from the Production Advisor finding must exist,
-- be valid/ready, and lead with the referenced FK column.
do $refund_fk_indexes$
declare
  expected record;
  actual_table text;
  actual_column text;
  valid boolean;
  ready boolean;
begin
  for expected in
    select * from (values
      ('digital_access_grants_customer_id_idx','digital_access_grants','customer_id'),
      ('digital_access_grants_product_id_idx','digital_access_grants','product_id'),
      ('refund_events_actor_id_idx','refund_events','actor_id'),
      ('refund_requests_approved_by_idx','refund_requests','approved_by'),
      ('refund_requests_completed_by_idx','refund_requests','completed_by'),
      ('refund_requests_order_id_idx','refund_requests','order_id'),
      ('service_delivery_events_actor_id_idx','service_delivery_events','actor_id'),
      ('service_delivery_events_seller_id_idx','service_delivery_events','seller_id')
    ) as v(index_name,table_name,column_name)
  loop
    select t.relname,a.attname,i.indisvalid,i.indisready
      into actual_table,actual_column,valid,ready
      from pg_class idx
      join pg_index i on i.indexrelid=idx.oid
      join pg_class t on t.oid=i.indrelid
      join pg_namespace n on n.oid=t.relnamespace
      join pg_attribute a on a.attrelid=t.oid and a.attnum=i.indkey[0]
     where n.nspname='public' and idx.relname=expected.index_name;
    if not found then raise exception 'Missing refund/delivery FK index: %',expected.index_name; end if;
    if actual_table<>expected.table_name or actual_column<>expected.column_name then
      raise exception 'Index % targets %.% instead of %.%',expected.index_name,actual_table,actual_column,expected.table_name,expected.column_name;
    end if;
    if valid is not true or ready is not true then
      raise exception 'Index % is not valid and ready',expected.index_name;
    end if;
  end loop;
end
$refund_fk_indexes$;
select 'All eight refund/delivery FK indexes exist and are valid' as result;
