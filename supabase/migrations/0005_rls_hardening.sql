-- Follow-up hardening: explicit admin read access and audit-safe policy boundaries.
begin;

drop policy if exists orders_read_participant on public.orders;
create policy orders_read_participant on public.orders for select to authenticated
using (customer_id=auth.uid() or seller_id=auth.uid() or public.has_any_role(array['super_admin','finance_admin','seller_admin','support_admin','analyst']));

drop policy if exists payments_read_customer on public.payments;
create policy payments_read_customer on public.payments for select to authenticated using (
 exists(select 1 from public.orders o where o.id=order_id and (o.customer_id=auth.uid() or public.has_any_role(array['super_admin','finance_admin'])))
);

drop policy if exists commissions_read_seller on public.commissions;
create policy commissions_read_seller on public.commissions for select to authenticated
using (seller_id=auth.uid() or public.has_any_role(array['super_admin','finance_admin','analyst']));

drop policy if exists refunds_read_requester on public.refunds;
create policy refunds_read_requester on public.refunds for select to authenticated
using (requested_by=auth.uid() or public.has_any_role(array['super_admin','finance_admin','support_admin']));

drop policy if exists payouts_read_seller on public.payouts;
create policy payouts_read_seller on public.payouts for select to authenticated
using (seller_id=auth.uid() or public.has_any_role(array['super_admin','finance_admin']));

drop policy if exists seller_profile_read_self on public.seller_profiles;
create policy seller_profile_read_self on public.seller_profiles for select to authenticated
using (user_id=auth.uid() or public.has_any_role(array['super_admin','seller_admin','support_admin']));

-- No authenticated insert/update/delete policies are added for money, ledger, or review tables.
-- Admin decisions must pass through the SECURITY DEFINER RPCs with in-function role checks.
commit;
