begin;
revoke execute on function public.order_item_has_settled_refund(uuid) from service_role;
commit;