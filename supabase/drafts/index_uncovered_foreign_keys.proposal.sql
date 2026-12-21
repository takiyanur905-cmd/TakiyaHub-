-- PROPOSAL ONLY — NOT AN APPROVED OR APPLIED LIVE MIGRATION.
-- Derived from the Live Supabase linter's 17 unindexed foreign-key findings.
-- Keep outside supabase/migrations until Live migration history and schema
-- have been reconciled and this proposal has been reviewed.
-- These indexes support joins and parent-row update/delete checks; they do not
-- change row access, RLS, or application behavior.
create index if not exists ledger_entries_account_id_idx on public.ledger_entries (account_id);
create index if not exists ledger_transactions_created_by_idx on public.ledger_transactions (created_by);
create index if not exists order_items_order_id_idx on public.order_items (order_id);
create index if not exists order_items_product_id_idx on public.order_items (product_id);
create index if not exists order_status_events_actor_id_idx on public.order_status_events (actor_id);
create index if not exists product_files_uploaded_by_idx on public.product_files (uploaded_by);
create index if not exists products_seller_id_idx on public.products (seller_id);
create index if not exists seller_application_documents_user_id_idx on public.seller_application_documents (user_id);
create index if not exists seller_applications_reviewer_id_idx on public.seller_applications (reviewer_id);
create index if not exists seller_payout_events_actor_id_idx on public.seller_payout_events (actor_id);
create index if not exists seller_payout_events_approved_by_idx on public.seller_payout_events (approved_by);
create index if not exists seller_payout_events_paid_by_idx on public.seller_payout_events (paid_by);
create index if not exists seller_payout_events_seller_id_idx on public.seller_payout_events (seller_id);
create index if not exists seller_payout_requests_approved_by_idx on public.seller_payout_requests (approved_by);
create index if not exists seller_payout_requests_paid_by_idx on public.seller_payout_requests (paid_by);
create index if not exists seller_payout_requests_rejected_by_idx on public.seller_payout_requests (rejected_by);
create index if not exists seller_payout_requests_reviewed_by_idx on public.seller_payout_requests (reviewed_by);
