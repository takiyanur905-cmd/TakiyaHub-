-- TakiyaHub: READ-ONLY live schema inventory.
-- Run independently from inspect_migration_history.sql in the correct project.
-- SELECT only; no schema or data changes.

-- 1) Existing marketplace tables.
select table_schema, table_name
from information_schema.tables
where table_schema = 'public'
  and table_type = 'BASE TABLE'
  and table_name in (
    'profiles','seller_applications','products','orders','order_items',
    'payment_records','ledger_accounts','ledger_transactions','ledger_entries',
    'refund_requests','seller_payout_requests','order_status_events',
    'audit_logs','platform_settings'
  )
order by table_name;

-- 2) Existing marketplace routines.
select routine_schema, routine_name, routine_type,
       data_type as return_type
from information_schema.routines
where routine_schema = 'public'
  and routine_name in (
    'is_admin','admin_review_seller_application','admin_review_product',
    'create_order','create_marketplace_order','record_verified_order_payment',
    'request_order_refund','admin_review_refund_request',
    'request_seller_payout','admin_review_seller_payout',
    'get_entitled_product_file','get_seller_payable_summary'
  )
order by routine_name, routine_type;

-- 3) Private digital delivery bucket metadata.
select id, name, public, file_size_limit
from storage.buckets
where id = 'takiya-product-files';
