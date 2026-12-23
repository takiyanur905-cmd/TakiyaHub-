-- pg-delta: transaction=false
-- Add the 17 foreign-key indexes identified by the 2026-12-23
-- Supabase Performance Advisor review.
--
-- Production rollout: run with Supabase CLI (not GitHub SQL integration),
-- which executes CREATE INDEX CONCURRENTLY outside a transaction.
-- Do not wrap this file in BEGIN/COMMIT or use apply_migration.
-- The statements are intentionally sequential: only one concurrent index
-- build runs at a time, including on tables with multiple target indexes.
--
-- Recovery: if a concurrent build fails and leaves an invalid index, inspect
-- pg_index.indisvalid/indisready, then DROP INDEX CONCURRENTLY that invalid
-- index before retrying this migration. Do not let IF NOT EXISTS hide an
-- invalid leftover index.

set lock_timeout = '5s';

create index concurrently if not exists ledger_entries_account_id_idx
  on public.ledger_entries(account_id);

create index concurrently if not exists ledger_transactions_created_by_idx
  on public.ledger_transactions(created_by);

create index concurrently if not exists order_items_order_id_idx
  on public.order_items(order_id);

create index concurrently if not exists order_items_product_id_idx
  on public.order_items(product_id);

create index concurrently if not exists order_status_events_actor_id_idx
  on public.order_status_events(actor_id);

create index concurrently if not exists product_files_uploaded_by_idx
  on public.product_files(uploaded_by);

create index concurrently if not exists products_seller_id_idx
  on public.products(seller_id);

create index concurrently if not exists seller_application_documents_user_id_idx
  on public.seller_application_documents(user_id);

create index concurrently if not exists seller_applications_reviewer_id_idx
  on public.seller_applications(reviewer_id);

create index concurrently if not exists seller_payout_events_actor_id_idx
  on public.seller_payout_events(actor_id);

create index concurrently if not exists seller_payout_events_approved_by_idx
  on public.seller_payout_events(approved_by);

create index concurrently if not exists seller_payout_events_paid_by_idx
  on public.seller_payout_events(paid_by);

create index concurrently if not exists seller_payout_events_seller_id_idx
  on public.seller_payout_events(seller_id);

create index concurrently if not exists seller_payout_requests_approved_by_idx
  on public.seller_payout_requests(approved_by);

create index concurrently if not exists seller_payout_requests_paid_by_idx
  on public.seller_payout_requests(paid_by);

create index concurrently if not exists seller_payout_requests_rejected_by_idx
  on public.seller_payout_requests(rejected_by);

create index concurrently if not exists seller_payout_requests_reviewed_by_idx
  on public.seller_payout_requests(reviewed_by);
