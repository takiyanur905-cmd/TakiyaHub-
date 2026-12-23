\\set ON_ERROR_STOP on
-- Verifies all 17 FK indexes exist, are valid/ready, and cover the intended
-- table/column as the leading key in disposable PostgreSQL.
do $fk_indexes$
declare
  expected record;
  actual_table text;
  actual_column text;
  valid boolean;
  ready boolean;
begin
  for expected in
    select * from (values
      ('ledger_entries_account_id_idx','ledger_entries','account_id'),
      ('ledger_transactions_created_by_idx','ledger_transactions','created_by'),
      ('order_items_order_id_idx','order_items','order_id'),
      ('order_items_product_id_idx','order_items','product_id'),
      ('order_status_events_actor_id_idx','order_status_events','actor_id'),
      ('product_files_uploaded_by_idx','product_files','uploaded_by'),
      ('products_seller_id_idx','products','seller_id'),
      ('seller_application_documents_user_id_idx','seller_application_documents','user_id'),
      ('seller_applications_reviewer_id_idx','seller_applications','reviewer_id'),
      ('seller_payout_events_actor_id_idx','seller_payout_events','actor_id'),
      ('seller_payout_events_approved_by_idx','seller_payout_events','approved_by'),
      ('seller_payout_events_paid_by_idx','seller_payout_events','paid_by'),
      ('seller_payout_events_seller_id_idx','seller_payout_events','seller_id'),
      ('seller_payout_requests_approved_by_idx','seller_payout_requests','approved_by'),
      ('seller_payout_requests_paid_by_idx','seller_payout_requests','paid_by'),
      ('seller_payout_requests_rejected_by_idx','seller_payout_requests','rejected_by'),
      ('seller_payout_requests_reviewed_by_idx','seller_payout_requests','reviewed_by')
    ) as v(index_name,table_name,column_name)
  loop
    select t.relname, a.attname, i.indisvalid, i.indisready
      into actual_table, actual_column, valid, ready
      from pg_class idx
      join pg_index i on i.indexrelid=idx.oid
      join pg_class t on t.oid=i.indrelid
      join pg_namespace n on n.oid=t.relnamespace
      join pg_attribute a on a.attrelid=t.oid and a.attnum=i.indkey[0]
     where n.nspname='public' and idx.relname=expected.index_name;

    if not found then
      raise exception 'Missing FK index: %', expected.index_name;
    end if;
    if actual_table <> expected.table_name or actual_column <> expected.column_name then
      raise exception 'FK index % targets %.% instead of %.%',
        expected.index_name, actual_table, actual_column,
        expected.table_name, expected.column_name;
    end if;
    if valid is not true or ready is not true then
      raise exception 'FK index % is not valid and ready', expected.index_name;
    end if;
  end loop;
end
$fk_indexes$;
