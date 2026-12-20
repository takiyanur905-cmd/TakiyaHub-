-- DRAFT ONLY — review with the canonical schema before applying.
-- Purpose: ensure browser roles cannot bypass create_order(), seller application
-- RPCs, or trusted order/payment state transitions with direct table writes.
-- This patch does not alter data and must be tested in an isolated database first.

begin;

-- Orders and order items are created only by create_order() and advanced by
-- trusted/admin RPCs. Browser roles receive read access through RLS, not writes.
revoke insert, update, delete on public.orders from anon, authenticated;
revoke insert, update, delete on public.order_items from anon, authenticated;

-- Seller applications are submitted and reviewed only through their guarded RPCs.
revoke insert, update, delete on public.seller_applications from anon, authenticated;

commit;

-- Verification (run after the patch in an isolated validation database):
do $assert$
begin
  if has_table_privilege('anon','public.orders','INSERT')
     or has_table_privilege('anon','public.orders','UPDATE')
     or has_table_privilege('anon','public.orders','DELETE')
     or has_table_privilege('authenticated','public.orders','INSERT')
     or has_table_privilege('authenticated','public.orders','UPDATE')
     or has_table_privilege('authenticated','public.orders','DELETE') then
    raise exception 'Browser roles still have direct order mutation privileges';
  end if;

  if has_table_privilege('anon','public.order_items','INSERT')
     or has_table_privilege('anon','public.order_items','UPDATE')
     or has_table_privilege('anon','public.order_items','DELETE')
     or has_table_privilege('authenticated','public.order_items','INSERT')
     or has_table_privilege('authenticated','public.order_items','UPDATE')
     or has_table_privilege('authenticated','public.order_items','DELETE') then
    raise exception 'Browser roles still have direct order-item mutation privileges';
  end if;

  if has_table_privilege('anon','public.seller_applications','INSERT')
     or has_table_privilege('anon','public.seller_applications','UPDATE')
     or has_table_privilege('anon','public.seller_applications','DELETE')
     or has_table_privilege('authenticated','public.seller_applications','INSERT')
     or has_table_privilege('authenticated','public.seller_applications','UPDATE')
     or has_table_privilege('authenticated','public.seller_applications','DELETE') then
    raise exception 'Browser roles still have direct seller-application mutation privileges';
  end if;
end
$assert$;
