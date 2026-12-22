-- Least-privilege client table grants for private marketplace and finance records.
-- RLS remains the row-level boundary; SQL grants now expose only operations used by the app.
begin;

-- Profile writes are restricted to the public profile fields. Signup and privileged
-- role/status changes continue through their trusted trigger/RPC paths.
revoke all on table public.profiles from public, anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (display_name, phone) on table public.profiles to authenticated;

-- Payment records are readable only to Admins and the customer owning the related order; never anonymous or client-writable.
revoke all on table public.payment_records from public, anon, authenticated;
-- The customer refund panel reads only these fields for the customer's own orders.
-- Keep provider references and other internal payment metadata unavailable to clients.
grant select (id, order_id, amount_minor, status, currency, created_at)
  on table public.payment_records to authenticated;

drop policy if exists payment_records_customer_read on public.payment_records;
create policy payment_records_customer_read on public.payment_records
  for select to authenticated
  using (
    exists (
      select 1 from public.orders o
      where o.id=payment_records.order_id
        and o.customer_id=(select auth.uid())
    )
  );

-- Seller applications are created and reviewed only through SECURITY DEFINER RPCs.
revoke all on table public.seller_applications from public, anon, authenticated;
grant select on table public.seller_applications to authenticated;

-- Checkout, order-item creation, and order-state changes use trusted RPCs.
revoke all on table public.orders, public.order_items from public, anon, authenticated;
grant select on table public.orders, public.order_items to authenticated;

-- Product-file metadata is seller-managed, but every operation remains subject to
-- the existing owner/status RLS policies. There is no anonymous metadata access.
revoke all on table public.product_files from public, anon, authenticated;
grant select, insert, update on table public.product_files to authenticated;

commit;
