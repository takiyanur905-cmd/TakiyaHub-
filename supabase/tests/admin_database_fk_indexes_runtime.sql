\set ON_ERROR_STOP on
-- Verifies all 17 Advisor-reported FK indexes are present in disposable CI.
do $fk_indexes$
declare
  expected text[] := array[
    'ledger_entries_account_id_idx',
    'ledger_transactions_created_by_idx',
    'order_items_order_id_idx',
    'order_items_product_id_idx',
    'order_status_events_actor_id_idx',
    'product_files_uploaded_by_idx',
    'products_seller_id_idx',
    'seller_application_documents_user_id_idx',
    'seller_applications_reviewer_id_idx',
    'seller_payout_events_actor_id_idx',
    'seller_payout_events_approved_by_idx',
    'seller_payout_events_paid_by_idx',
    'seller_payout_events_seller_id_idx',
    'seller_payout_requests_approved_by_idx',
    'seller_payout_requests_paid_by_idx',
    'seller_payout_requests_rejected_by_idx',
    'seller_payout_requests_reviewed_by_idx'
  ];
  missing text;
begin
  select string_agg(x.index_name,', ') into missing
    from unnest(expected) as x(index_name)
   where to_regclass('public.'||x.index_name) is null;
  if missing is not null then raise exception 'Missing FK indexes: %',missing; end if;
end
$fk_indexes$;
