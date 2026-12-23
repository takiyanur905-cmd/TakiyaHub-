-- Production migration: add indexes covering all eight previously unindexed foreign keys
-- identified by the Supabase Performance Advisor.
create index if not exists digital_access_grants_customer_id_idx
  on public.digital_access_grants(customer_id);
create index if not exists digital_access_grants_product_id_idx
  on public.digital_access_grants(product_id);
create index if not exists refund_events_actor_id_idx
  on public.refund_events(actor_id);
create index if not exists refund_requests_approved_by_idx
  on public.refund_requests(approved_by);
create index if not exists refund_requests_completed_by_idx
  on public.refund_requests(completed_by);
create index if not exists refund_requests_order_id_idx
  on public.refund_requests(order_id);
create index if not exists service_delivery_events_actor_id_idx
  on public.service_delivery_events(actor_id);
create index if not exists service_delivery_events_seller_id_idx
  on public.service_delivery_events(seller_id);
